"""Run item 10 against a disposable service DB and Android emulator.

Install the debug APK on a clean emulator and grant local network permission
where required. Pass the host URL, emulator URL, and the service's SQLite path.
"""

import argparse
import calendar
import json
import re
import sqlite3
import struct
import subprocess
import time
import uuid
import xml.etree.ElementTree as ET
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen


PACKAGE = "com.togetherkeep.android"
ACTIVITY = PACKAGE + "/.app.MainActivity"
PASSWORD = "device-test-password"


def wait_for(predicate, reason, timeout=20):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = predicate()
        if result:
            return result
        time.sleep(0.25)
    raise AssertionError(reason)


class Device:
    def __init__(self, adb, serial, evidence):
        self.command = [adb, "-s", serial]
        self.evidence = evidence

    def run(self, *args):
        try:
            return subprocess.check_output([*self.command, *args], timeout=35, stderr=subprocess.STDOUT)
        except subprocess.CalledProcessError as error:
            output = (error.output or b"").decode("utf-8", "replace").strip()
            raise AssertionError(f"adb {' '.join(args)} failed: {output}") from error

    def launch(self):
        # System UI may still be settling right after boot; retry the cold start
        # and keep the am output in the failure message when it never works.
        last = None
        for _ in range(5):
            try:
                self.run("shell", "am", "start", "-W", "-n", ACTIVITY)
                return
            except AssertionError as error:
                last = error
                time.sleep(2)
        raise AssertionError(f"Android activity did not start: {last}")

    def nodes(self):
        # uiautomator can return "null root node" while a window transition is
        # in flight; retry briefly instead of failing on that transient state.
        last = None
        for _ in range(5):
            try:
                self.run("shell", "uiautomator", "dump", "/sdcard/togetherkeep-test.xml")
                raw = self.run("exec-out", "cat", "/sdcard/togetherkeep-test.xml").decode("utf-8", "replace")
                if "<hierarchy" in raw:
                    return list(ET.fromstring(raw).iter("node"))
                last = raw.strip()[:200]
            except (AssertionError, ET.ParseError) as error:
                last = error
            time.sleep(0.5)
        raise AssertionError(f"Android UI hierarchy unavailable: {last}")

    @staticmethod
    def bounds(node):
        return tuple(map(int, re.findall(r"\d+", node.attrib["bounds"])))

    @staticmethod
    def todo_row(nodes, title):
        return next(node for node in reversed(nodes) if node.get("clickable") == "true"
                    and any(child.get("text") == title for child in node.iter("node")))

    def find(self, label):
        return wait_for(
            lambda: next((node for node in self.nodes() if node.get("text") == label), None) is not None,
            f"Android label missing: {label}",
        )

    def tap(self, label, index=0):
        node = wait_for(
            lambda: [node for node in self.nodes() if node.get("text") == label and node.get("enabled") == "true"],
            f"Android action unavailable: {label}",
        )[index]
        self.tap_node(node)

    def tap_node(self, node):
        left, top, right, bottom = self.bounds(node)
        self.run("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))

    def swipe_left(self, label):
        nodes = self.nodes()
        width = max(self.bounds(node)[2] for node in nodes)
        node = next(node for node in nodes if node.get("text") == label)
        _, top, _, bottom = self.bounds(node)
        y = str((top + bottom) // 2)
        self.run("shell", "input", "swipe", str(width * 3 // 4), y, str(width // 4), y, "320")

    def keys(self, *keys):
        self.run("shell", "input", "keyevent", *keys)

    def enter(self, value):
        # Fast key-event input can drop a character on a software-rendered
        # emulator; verify the focused field and retype instead of failing at
        # the subsequent login with a misleading 401.
        for _ in range(3):
            self.run("shell", "input", "text", value)
            time.sleep(0.3)
            focused = [node for node in self.nodes()
                       if node.get("class") == "android.widget.EditText" and node.get("focused") == "true"]
            if focused and len(focused[0].get("text", "")) == len(value):
                return
            self.run("shell", "input", "keyevent", "KEYCODE_MOVE_END",
                     *(["KEYCODE_DEL"] * (len(value) + 40)))
        raise AssertionError(f"Android text input mismatch for {value!r}")

    def screenshot(self, name):
        (self.evidence / (name + ".png")).write_bytes(self.run("exec-out", "screencap", "-p"))
        self.nodes()
        (self.evidence / (name + ".xml")).write_bytes(
            self.run("exec-out", "cat", "/sdcard/togetherkeep-test.xml")
        )

    def assert_card_divider(self, left, progress, preview_top):
        # API 36+ emulator screencap is a 16-byte header followed by RGBA/RGBX pixels.
        frame = self.run("exec-out", "screencap")
        width, height, pixel_format, _ = struct.unpack_from("<4I", frame)
        assert pixel_format in (1, 2) and len(frame) == 16 + width * height * 4, "Unexpected screenshot format"

        def pixel(x, y):
            offset = 16 + (y * width + x) * 4
            return frame[offset:offset + 3]

        _, progress_top, right, progress_bottom = progress
        tolerance = max(2, round((right - left) * 0.02))
        max_gap = max(2, (progress_bottom - progress_top) // 4)
        for y in range(progress_bottom, min(preview_top, progress_bottom + max_gap + 1)):
            middle = (left + right) // 2
            line = pixel(middle, y)
            if pixel(middle, y - 1) != line and all(pixel(x, y) == line
                                                   for x in range(left + tolerance, right - tolerance + 1)):
                line_end = right - tolerance
                while line_end < width and pixel(line_end, y) == line:
                    line_end += 1
                assert abs(line_end - right) <= tolerance, "Progress is not aligned with the divider's right edge"
                return
        raise AssertionError("No continuous divider immediately below progress")


class Service:
    def __init__(self, url):
        self.url = url

    def request(self, path, body=None, token="", status=200):
        headers = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
        data = None if body is None else json.dumps(body).encode()
        try:
            with urlopen(Request(self.url + path, data=data, headers=headers), timeout=10) as response:
                result = json.load(response)
                actual = response.status
        except HTTPError as error:
            actual, result = error.code, json.load(error)
        assert actual == status, (path, status, actual, result)
        return result

    def snapshot(self, token, todo):
        todos = self.request("/state", token=token)["todos"]
        return next((entry for entry in todos if entry["id"] == todo), None)


def exercise(device, service, emulator_url, database):
    suffix = uuid.uuid4().hex[:6]
    owner_name, partner_name = "Owner" + suffix, "Partner" + suffix
    owner, partner = [
        service.request("/register", {"username": name, "password": PASSWORD})["token"]
        for name in (owner_name, partner_name)
    ]
    empty_cards = {
        label: service.request("/todos", {"title": label}, owner)["id"]
        for label in ("DifferentDayCard", "LastCard", "NextCard", "ShortCard")
    }
    title = "LongCard"
    todo = service.request("/todos", {"title": title}, owner)["id"]
    path = "/todos/" + todo
    code = service.request(path + "/invite", {}, owner)["code"]
    service.request("/join", {"code": code}, partner)

    def item(text, who):
        return service.request(path + "/items", {"text": text, "requestId": uuid.uuid4().hex}, who)["id"]

    own_item = item("OwnerItem", owner)
    partner_item = item("PartnerItem", partner)
    legacy_item = item("LegacyItem", owner)
    card_timestamp = 1706961600  # 2024-02-03 at 12:00 UTC; assert using the emulator's time zone.

    def emulated_date(timestamp):
        return device.run("shell", "date", "-d", f"@{timestamp}", "+%Y-%m-%d").decode().strip()

    card_date = emulated_date(card_timestamp)
    seeded = {"LongCard": card_timestamp}
    with sqlite3.connect(database) as connection:
        connection.execute("UPDATE items SET creator=NULL WHERE id=?", (legacy_item,))
        connection.execute("UPDATE todos SET created_at=? WHERE id=?", (card_timestamp * 1000, todo))
        connection.execute("UPDATE todos SET created_at=NULL WHERE id=?", (empty_cards["ShortCard"],))
        for label, date in (("NextCard", (2023, 2, 3)), ("LastCard", (2024, 3, 3)),
                            ("DifferentDayCard", (2024, 2, 5))):
            timestamp = calendar.timegm((*date, 12, 0, 0))
            seeded[label] = timestamp
            connection.execute("UPDATE todos SET created_at=? WHERE id=?", (timestamp * 1000, empty_cards[label]))

    device.launch()
    device.tap("用户名")
    device.enter(owner_name)
    device.tap("密码")
    device.enter(PASSWORD)
    # Tap the existing URL by its editable value and replace it.
    editors = [node for node in device.nodes() if node.get("class") == "android.widget.EditText"]
    device.tap_node(editors[-1])
    device.keys("KEYCODE_MOVE_END", *["KEYCODE_DEL"] * len(editors[-1].get("text", "")))
    device.enter(emulator_url)
    device.keys("KEYCODE_BACK")
    device.tap("登录", index=-1)
    device.find("新建 Todo")

    nodes = device.nodes()
    labels = {node.get("text"): node for node in nodes}
    assert "Todo 面板" not in labels
    card = Device.todo_row(nodes, title)
    # The device signs in as the owner, so own lists name the creator 「我」.
    me = "我"
    # The creator line is one accessibility node carrying the whole sentence.
    creator = next((node for node in card.iter("node")
                    if node.get("content-desc") == f"由 {me} 在 {card_date} 创建"), None)
    assert creator is not None, "Creator line is missing from the card"
    members = next((node for node in card.iter("node") if partner_name in node.get("content-desc", "")
                    and "共 2 人" in node.get("content-desc", "")), None)
    assert members is not None, "Collaborator count is missing"
    card_texts = {node.get("text", "") for node in card.iter("node")}
    assert "仅自己" not in card_texts and "共 2 人" not in card_texts, "The card must not show the member count"
    assert not any(node.get("content-desc") in ("个人清单", "协作清单") for node in card.iter("node")), \
        "A card must not carry the personal/collaboration icon"
    short_card = Device.todo_row(nodes, "ShortCard")
    assert any(node.get("content-desc") == f"由 {me} 创建" for node in short_card.iter("node")), \
        "A card without a creation time must omit the date from the creator line"
    for label in (title, "ShortCard", "NextCard", "LastCard", "更多", "全部", "归档", "卡片", "列表",
                  "0/3", "0/0"):
        assert label in labels, label
    assert Device.bounds(labels["全部"])[0] < Device.bounds(labels["卡片"])[0]
    assert Device.bounds(labels[title])[3] <= Device.bounds(creator)[1]
    progress = Device.bounds(labels["0/3"])
    assert Device.bounds(creator)[3] <= progress[1], "Progress overlaps the creator"
    assert Device.bounds(creator)[0] < progress[0], "The creator line must start left of the progress"
    assert Device.bounds(members)[3] <= progress[1], "Progress overlaps the collaborator stack"
    device.assert_card_divider(Device.bounds(labels[title])[0], progress, Device.bounds(labels["OwnerItem"])[1])
    assert Device.bounds(labels["NextCard"])[1] < Device.bounds(labels["LastCard"])[1], "Cards aligned in rows"
    device.screenshot("01-waterfall")
    device.tap("归档")
    device.find("暂无归档的 Todo")
    device.tap("全部")
    device.find(title)
    check = next(node for node in device.nodes() if node.get("content-desc") == "完成：OwnerItem")
    device.tap_node(check)
    device.find("1/3")
    completed = {node.get("text"): node for node in device.nodes()}
    assert Device.bounds(completed["LegacyItem"])[1] < Device.bounds(completed["OwnerItem"])[1]
    uncheck = next(node for node in device.nodes() if node.get("content-desc") == "取消完成：OwnerItem")
    device.tap_node(uncheck)
    device.find("0/3")
    device.tap("列表")
    device.find(title)
    list_nodes = device.nodes()

    def row_creator(label, icon):
        row_nodes = tuple(Device.todo_row(list_nodes, label).iter("node"))
        assert any(node.get("content-desc") == icon for node in row_nodes), f"{label} is missing its list icon"
        spoken = [node.get("content-desc") for node in row_nodes
                  if node.get("content-desc", "").startswith("由 ")]
        assert len(spoken) == 1, f"{label} is missing a creator line: {spoken}"
        return spoken[0]

    # Compare the creator line against the emulator's own time zone, not the host's.
    assert row_creator(title, "协作清单") == f"由 {me} 在 {emulated_date(seeded['LongCard'])} 创建"
    for label in ("NextCard", "LastCard", "DifferentDayCard"):
        assert row_creator(label, "个人清单") == f"由 {me} 在 {emulated_date(seeded[label])} 创建"
    device.tap("卡片")
    device.tap("ShortCard")
    device.find("创建时间未知")
    device.tap("‹  面板")
    device.find(title)
    device.tap(title)
    nodes = device.nodes()
    assert not any(node.get("text") == "删除" for node in nodes)
    assert any(re.search(r"\d{1,2}:\d{2}", node.get("text", ""))
               for node in nodes if node.get("text", "").startswith("创建于"))
    device.find("LegacyItem")
    device.screenshot("02-owner-permissions")

    service.request(path + "/delete", {"requestId": "wrong-todo-owner"}, partner, 403)
    service.request(path + "/delete-item", {"itemId": own_item, "requestId": "wrong-item-owner"}, partner, 403)
    service.request(path + "/delete-item", {"itemId": partner_item, "requestId": "wrong-partner-item"}, owner, 403)
    service.request(path + "/delete-item", {"itemId": legacy_item, "requestId": "unknown-creator"}, owner, 403)

    device.tap(title)
    device.find("取消")
    service.request(path + "/lock", {}, partner, 423)
    device.screenshot("03-title-lock")
    device.tap(title)
    device.keys("KEYCODE_MOVE_END", *["KEYCODE_DEL"] * len(title))
    device.enter("SavedTitle")
    device.tap("完成")
    device.find("SavedTitle")
    saved = service.snapshot(partner, todo)
    assert saved["title"] == "SavedTitle" and saved["titleVersion"] == 2 and saved["lock"] is None, saved

    # The second client takes over after save, and Android shows its lock.
    lease = service.request(path + "/lock", {}, partner)["lease"]
    device.find(partner_name + "正在编辑 · 此 Todo 暂时只读")
    service.request(path + "/unlock", {"lease": lease}, partner)
    device.tap("更多")
    device.tap("编辑标题")
    device.tap("取消")
    device.tap("放弃修改")
    # closeEditor releases the lease in a coroutine; give the app a moment
    # instead of racing the server snapshot immediately after the tap.
    wait_for(lambda: service.snapshot(partner, todo)["lock"] is None, "Cancelled editor kept the lock", timeout=10)
    lease = service.request(path + "/lock", {}, partner)["lease"]
    service.request(path + "/unlock", {"lease": lease}, partner)

    # Force-stop the Android process without gracefully releasing its lease.
    device.tap("更多")
    device.tap("编辑标题")
    device.find("取消")
    device.run("shell", "am", "force-stop", PACKAGE)
    service.request(path + "/lock", {}, partner, 423)
    wait_for(lambda: service.snapshot(partner, todo)["lock"] is None, "Abandoned lock did not expire", timeout=70)
    lease = service.request(path + "/lock", {}, partner)["lease"]
    service.request(path + "/unlock", {"lease": lease}, partner)
    print("PASS title contention, save, cancel and force-stop expiry", flush=True)

    device.launch()
    device.tap("SavedTitle")
    device.swipe_left("OwnerItem")
    device.tap("删除")
    device.find("删除此事项？")
    device.screenshot("04-delete-item")
    dialog = [node for node in device.nodes() if node.get("text") == "删除"]
    device.tap_node(dialog[-1])
    wait_for(lambda: own_item not in {i["id"] for i in service.snapshot(partner, todo)["items"]}, "Owner item remains")
    service.request(path + "/delete-item", {"itemId": partner_item, "requestId": "delete-partner-item"}, partner)
    assert {i["id"] for i in service.snapshot(partner, todo)["items"]} == {legacy_item}
    device.tap("更多")
    device.tap("删除 Todo")
    device.find("删除此 Todo？")
    device.tap("删除")
    device.find("新建 Todo")
    assert service.snapshot(partner, todo) is None
    print("PASS waterfall, navigation and creator-scoped deletion", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--host-url", required=True)
    parser.add_argument("--emulator-url", required=True)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, required=True)
    args = parser.parse_args()
    args.evidence.mkdir(parents=True, exist_ok=True)
    device = Device(args.adb, args.serial, args.evidence)
    try:
        exercise(device, Service(args.host_url), args.emulator_url, args.db)
    except Exception:
        try:
            device.screenshot("failure")
        except Exception as error:
            print(f"Could not capture device state: {error}", flush=True)
        raise


if __name__ == "__main__":
    main()
