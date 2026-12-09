import base64
import json
import os
from pathlib import Path
import random
import re
import struct
import subprocess as sp
import sys
import tempfile
import time
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
import zlib

OUTPUT = Path(sys.argv[1]).resolve()
ADB = os.environ.get("ADB", "adb")
SERIAL = os.environ["ANDROID_SERIAL"]
APP = "com.togetherkeep.android"
PORT = os.environ.get("PROFILE_TEST_PORT", "18787")
BASE = "http://127.0.0.1:" + PORT
DEVICE_BASE = BASE
PASS = "local-test-pass"
OLD_NAME = "ProfileLegacy"
OTHER_NAME = "ProfileSecond"
NEW_NAME = "P" * 40
SMALL_AVATAR = "TogetherKeepAvatar.png"
LARGE_AVATAR = "TogetherKeepLargeAvatar.png"


def adb(*args, timeout=25):
    try:
        return sp.check_output([ADB, "-s", SERIAL, *args], timeout=timeout, stderr=sp.PIPE)
    except sp.CalledProcessError as error:
        raise RuntimeError(f"adb {args[0]} exited {error.returncode}") from None
    except sp.TimeoutExpired:
        raise RuntimeError(f"adb {args[0]} timed out") from None


def api(path, method="GET", payload=None, token=None, expected=200):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(BASE + path, method=method, headers=headers,
        data=json.dumps(payload).encode("utf-8") if payload is not None else None)
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            code = response.status
            if code == expected:
                return json.load(response)
    except urllib.error.HTTPError as error:
        with error:
            code = error.code
        if code == expected:
            return {}
    raise AssertionError(f"{method} {path}: expected HTTP {expected}, got {code}")


def wait_server(process):
    for _ in range(60):
        if process.poll() is not None:
            raise RuntimeError("Backend quit")
        try:
            api("/health")
            return
        except OSError:
            time.sleep(.25)
    raise RuntimeError("Backend never started")


def start_service(file, log_name, database):
    with (OUTPUT / log_name).open("w", encoding="utf-8") as log:
        return sp.Popen([sys.executable, str(OUTPUT / file), "--port", PORT, "--db", str(database)],
            stdout=log, stderr=sp.STDOUT)


def stop_service(process):
    if process and process.poll() is None:
        process.terminate()
        process.wait(timeout=10)


def login(name):
    return api("/login", "POST", {"username": name, "password": PASS})


def profile(token):
    return api("/me", token=token)["user"]


def nodes():
    adb("shell", "uiautomator", "dump", "/sdcard/profile-window.xml")
    data = adb("exec-out", "cat", "/sdcard/profile-window.xml")
    return list(ET.fromstring(data).iter("node"))


def show(label, exact=True, timeout=15):
    t = time.monotonic() + timeout
    current = []
    while time.monotonic() < t:
        current = nodes()
        for n in current:
            strings = (n.get("text", ""), n.get("content-desc", ""))
            if any(label == s if exact else label in s for s in strings):
                return n
        time.sleep(.3)
    raise AssertionError((label, [(n.get("text"), n.get("content-desc")) for n in current]))


def tap_node(n):
    x1, y1, x2, y2 = map(int, re.findall(r"\d+", n.attrib["bounds"]))
    adb("shell", "input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))


def tap(label, exact=True):
    tap_node(show(label, exact))


def tap_last(label):
    # The login screen renders both a "登录" heading and a "登录" button; the
    # button is the last match and the heading is not clickable.
    matches = [n for n in nodes() if label in (n.get("text"), n.get("content-desc"))]
    assert matches, label
    tap_node(matches[-1])


def field_labels(node):
    return [child.get("text", "") for child in node if child.get("class") == "android.widget.TextView"]


def text_field(label, content=None):
    # Compose renders the OutlinedTextField label as a child TextView; match
    # that hint too, otherwise an empty field cannot be addressed by label.
    candidates = [n for n in nodes() if n.get("class") == "android.widget.EditText"
        and (label in n.get("text", "") or label in field_labels(n)
             or (content is not None and content in n.get("text", "")))]
    assert len(candidates) == 1, (label, content, [(n.get("text"), n.get("bounds")) for n in nodes() if n.get("class") == "android.widget.EditText"])
    return candidates[0]


def type_text(value):
    # Fast key-event input can drop a character on a software-rendered
    # emulator; verify the focused field and retype instead of failing later.
    for _ in range(3):
        adb("shell", "input", "text", value)
        time.sleep(.3)
        focused = [n.get("text", "") for n in nodes()
                   if n.get("class") == "android.widget.EditText" and n.get("focused") == "true"]
        if focused and len(focused[0]) == len(value):
            return
        adb("shell", "input", "keyevent", "KEYCODE_MOVE_END",
            *(["KEYCODE_DEL"] * (len(value) + 40)))
    raise AssertionError(f"input mismatch: {value!r} -> {focused!r}")


def write_field(label, new, existing=None):
    tap_node(text_field(label, existing))
    adb("shell", "input", "keyevent", "KEYCODE_MOVE_END")
    adb("shell", "input", "keyevent", *(["KEYCODE_DEL"] * 80))
    type_text(new)
    ime = adb("shell", "dumpsys", "input_method").decode(errors="replace")
    if "mInputShown=true" in ime or "mIsInputViewShown=true" in ime:
        adb("shell", "input", "keyevent", "KEYCODE_BACK")


def shot(file):
    png = adb("exec-out", "screencap", "-p")
    assert png.startswith(b"\x89PNG\r\n\x1a\n") and len(png) > 1000, file
    (OUTPUT / file).write_bytes(png)


def profile_page():
    tap("更多")
    tap("个人资料")
    show("编辑资料")


def app_login(username=OLD_NAME):
    show("创建新账号")
    write_field("用户名", username)
    write_field("密码", PASS)
    write_field("服务地址", DEVICE_BASE, "https://service-dprkqbfy.sealosbja.site")
    tap_last("登录")
    show("更多", timeout=25)


def app_logout():
    tap("更多")
    tap("退出账号", exact=False)
    tap("退出")
    show("创建新账号")


def assert_absent(*labels):
    current = nodes()
    assert all(not any(label in (node.get("text"), node.get("content-desc")) for node in current)
               for label in labels), "Unexpected controls or stale member profile values"


def share_todo(title, owner_token, member_token):
    todo = api("/todos", "POST", {"title": title}, owner_token)["id"]
    code = api(f"/todos/{todo}/invite", "POST", {}, owner_token)["code"]
    assert api("/join", "POST", {"code": code}, member_token)["id"] == todo
    return todo


def member_profile_checks(owner_token, peer_token, saved):
    member_path = "/users/" + saved["id"] + "/profile"
    peer_id = profile(peer_token)["id"]
    api(member_path, expected=401)
    api(member_path, token=peer_token, expected=404)
    api(member_path, "PATCH", {"name": "RenamedByPeer"}, peer_token, expected=404)
    first = share_todo("ProfileSharedOne", owner_token, peer_token)
    second = share_todo("ProfileSharedTwo", owner_token, peer_token)
    assert api(member_path, token=peer_token)["user"] == saved
    api(member_path, "PATCH", {"name": "RenamedByPeer"}, peer_token, expected=404)
    assert profile(owner_token) == saved

    tap("返回面板")
    app_logout()
    app_login(OTHER_NAME)
    tap("ProfileSharedOne")
    tap("成员", exact=False)
    tap("查看资料")
    show("协作者资料")
    show(saved["name"])
    show("男")
    show("头像")
    assert_absent("编辑资料", "保存", "选择头像")
    shot("06-member-readonly.png")

    updated_name = "UpdatedAfterMemberOpened"
    api("/me", "PATCH", {"name": updated_name, "gender": "other"}, owner_token)
    tap("刷新资料")
    show(updated_name)
    show("其他")
    api(f"/todos/{first}/remove-member", "POST", {"userId": peer_id}, owner_token)
    tap("刷新资料")
    show(updated_name)
    show("头像")
    shot("07-member-still-shared.png")

    api(f"/todos/{second}/remove-member", "POST", {"userId": peer_id}, owner_token)
    tap("刷新资料")
    show("资料暂不可查看")
    assert_absent(updated_name, "头像", "其他", "姓名", "性别")
    shot("08-member-access-revoked.png")
    api(member_path, token=peer_token, expected=404)
    api("/me", "PATCH", {"name": saved["name"], "gender": saved["gender"]}, owner_token)
    tap("返回清单")
    app_logout()
    app_login()
    profile_page()
    show(saved["name"])
    print("Member profile read-only, refreshed, preserved for one shared Todo and hidden when last access was revoked",
          flush=True)


def png_chunk(name, data):
    return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))


def avatar_png(width, height, pixels):
    return (b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress(pixels)) + png_chunk(b"IEND", b""))


def seed_image(filename, image):
    file = OUTPUT / filename
    file.write_bytes(image)
    remote = "/sdcard/Pictures/" + filename
    adb("shell", "mkdir", "-p", "/sdcard/Pictures")
    adb("push", str(file), remote)
    adb("shell", "am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
        "-d", "file://" + remote)


def small_avatar():
    pixels = b"".join(b"\0" + b"".join(bytes((20, 80, 170)) if x < 60 else bytes((235, 150, 40))
        for x in range(120)) for _ in range(120))
    return avatar_png(120, 120, pixels)


def choose_avatar(filename, evidence):
    tap("选择头像")
    time.sleep(2)
    picker_nodes = nodes()
    (OUTPUT / evidence).write_bytes(adb("exec-out", "cat", "/sdcard/profile-window.xml"))
    names = [node for node in picker_nodes if filename in
             (node.get("text", "") + node.get("content-desc", ""))]
    choices = [node for node in picker_nodes if node.get("clickable") == "true" and
        (node.get("resource-id", "").endswith(":id/icon_thumbnail") or
         node.get("content-desc", "").startswith(("Photo", "照片", "Image")))]
    # The system photo picker does not expose filenames; the seeded image is
    # the newest tile, described as "Photo taken on ...".
    photos = [node for node in picker_nodes
              if (node.get("text", "") + node.get("content-desc", "")).startswith(("Photo taken", "照片", "Image"))]
    if names or choices or photos:
        tap_node((names or choices or photos)[0])
    else:
        tap(filename, exact=False)
    time.sleep(1)
    # Some picker versions require an explicit confirmation after selection.
    current = nodes()
    for label in ("Add", "添加", "完成", "Done"):
        if any(label in (node.get("text"), node.get("content-desc")) for node in current):
            tap(label)
            break
    show("头像")


def oversized_avatar_checks(token, saved):
    rng = random.Random(11)
    pixels = b"".join(b"\0" + rng.randbytes(297 * 3) for _ in range(295))
    image = avatar_png(297, 295, pixels)
    assert len(image) > 256 * 1024
    oversized = "data:image/png;base64," + base64.b64encode(image).decode()
    invalid = "data:image/png;base64," + base64.b64encode(b"invalid image contents").decode()
    api("/me", "PATCH", {"avatar": oversized}, token, expected=413)
    api("/me", "PATCH", {"avatar": invalid}, token, expected=400)
    assert profile(token) == saved
    print("Backend refused invalid and oversized submitted images, and retained the saved profile", flush=True)

    adb("shell", "rm", "-f", "/sdcard/Pictures/" + SMALL_AVATAR)
    width, height = 1280, 1024
    pixels = b"".join(b"\0" + rng.randbytes(width * 3) for _ in range(height))
    large_image = avatar_png(width, height, pixels)
    assert len(large_image) > 256 * 1024
    seed_image(LARGE_AVATAR, large_image)
    tap("编辑资料")
    choose_avatar(LARGE_AVATAR, "picker-large.xml")
    tap("保存")
    show("编辑资料", timeout=25)
    compressed = profile(token)
    assert compressed["avatar"].startswith("data:image/jpeg;base64,")
    assert len(base64.b64decode(compressed["avatar"].split(",")[1])) <= 256 * 1024
    assert compressed == {**saved, "avatar": compressed["avatar"]}
    shot("09-compressed-avatar.png")
    print("App compressed a valid oversized source to a compliant JPEG", flush=True)
    return compressed


def exercise():
    old_token = login(OLD_NAME)["token"]
    other_token = api("/register", "POST", {"username": OTHER_NAME, "password": PASS},
        expected=200)["token"]
    initial = profile(old_token)
    assert initial == {"id": initial["id"], "name": OLD_NAME, "avatar": None, "gender": None}
    assert set(api("/state", token=old_token)["user"]) == {"id", "name"}
    print("Legacy database migrated, and old state shape preserved", flush=True)
    adb("install", "-r", sys.argv[2], timeout=90)
    assert b"Success" in adb("shell", "pm", "clear", APP)
    if int(adb("shell", "getprop", "ro.build.version.sdk").decode().strip()) >= 37:
        adb("shell", "pm", "grant", APP, "android.permission.ACCESS_LOCAL_NETWORK")
    adb("shell", "settings", "put", "secure", "show_ime_with_hard_keyboard", "1")
    adb("shell", "am", "start", "-n", APP + "/.app.MainActivity")
    seed_image(SMALL_AVATAR, small_avatar())
    app_login()
    profile_page()
    show(OLD_NAME)
    show("未设置")
    show("默认头像")
    shot("01-legacy-profile.png")
    tap("编辑资料")
    write_field("姓名", "CancelledDraft", OLD_NAME)
    tap("女")
    tap("取消")
    show(OLD_NAME)
    assert profile(old_token) == initial
    assert "PATCH /me" not in (OUTPUT / "profile-server.log").read_text(encoding="utf-8")
    print("Editing and cancelling sent no PATCH and kept legacy values", flush=True)

    tap("编辑资料")
    write_field("姓名", NEW_NAME + "Q", OLD_NAME)
    tap("其他")
    tap("保存")
    show("姓名为空或超过长度限制")
    show("编辑个人资料")
    assert profile(old_token) == initial
    assert '"PATCH /me HTTP/1.1" 400' in (OUTPUT / "profile-server.log").read_text(encoding="utf-8")
    shot("02-failed-save.png")
    tap("取消")
    show(OLD_NAME)
    print("Server rejected 41 characters atomically", flush=True)

    tap("编辑资料")
    write_field("姓名", NEW_NAME, OLD_NAME)
    tap("男")
    choose_avatar(SMALL_AVATAR, "picker.xml")
    shot("03-edit-avatar.png")
    tap("保存")
    show("编辑资料", timeout=25)
    show(NEW_NAME)
    show("男")
    show("头像")
    saved = profile(old_token)
    assert saved["name"] == NEW_NAME and saved["gender"] == "male"
    assert saved["avatar"].startswith("data:image/png;base64,")
    assert base64.b64decode(saved["avatar"].split(",")[1]) == small_avatar()
    tap("返回面板")
    app_logout()
    app_login()
    profile_page()
    show(NEW_NAME)
    show("男")
    show("头像")
    assert login(OLD_NAME)["user"]["name"] == NEW_NAME
    shot("04-relogin-persisted.png")
    print("App saved all three fields, and they persisted after logout and login by original username", flush=True)

    api("/me", "PATCH", {"userId": saved["id"], "name": "Forbidden"}, other_token, expected=400)
    assert profile(other_token)["name"] == OTHER_NAME and profile(old_token) == saved
    print("Two-account API verification rejected another account target and preserved both accounts", flush=True)
    member_profile_checks(old_token, other_token, saved)
    saved = oversized_avatar_checks(old_token, saved)

    tap("编辑资料")
    tap("移除头像")
    tap("未设置")
    tap("保存")
    show("编辑资料")
    show(NEW_NAME)
    show("默认头像")
    show("未设置")
    cleared = profile(old_token)
    assert cleared == {**saved, "avatar": None, "gender": None}
    shot("05-cleared-optionals.png")
    print("App cleared both optional values and preserved the omitted name", flush=True)


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    assert adb("get-state").strip() == b"device"
    sdk = adb("shell", "getprop", "ro.build.version.sdk").decode().strip()
    fingerprint = adb("shell", "getprop", "ro.build.fingerprint").decode().strip()
    print(f"ADB device: {SERIAL}, API {sdk}, {fingerprint}", flush=True)
    ime_setting = adb("shell", "settings", "get", "secure", "show_ime_with_hard_keyboard").decode().strip()
    adb("reverse", "tcp:" + PORT, "tcp:" + PORT)
    try:
        with tempfile.TemporaryDirectory(prefix="togetherkeep-profile-") as tmp:
            database = Path(tmp) / "integration.sqlite3"
            old = current = None
            try:
                old = start_service("legacy-server.py", "legacy-server.log", database)
                wait_server(old)
                api("/register", "POST", {"username": OLD_NAME, "password": PASS})
                stop_service(old)
                current = start_service("profile-server.py", "profile-server.log", database)
                wait_server(current)
                exercise()
            except Exception:
                try:
                    shot("failure.png")
                    nodes()
                    (OUTPUT / "failure.xml").write_bytes(adb("exec-out", "cat", "/sdcard/profile-window.xml"))
                except Exception as error:
                    print(f"Failure evidence unavailable: {error}", file=sys.stderr)
                raise
            finally:
                stop_service(old)
                stop_service(current)
    finally:
        cleanup = [
            ("reverse", "--remove", "tcp:" + PORT),
            ("shell", "pm", "clear", APP),
            ("shell", "rm", "-f", "/sdcard/Pictures/" + SMALL_AVATAR,
             "/sdcard/Pictures/" + LARGE_AVATAR, "/sdcard/profile-window.xml"),
            ("shell", "settings", "delete", "secure", "show_ime_with_hard_keyboard")
            if ime_setting == "null" else
            ("shell", "settings", "put", "secure", "show_ime_with_hard_keyboard", ime_setting),
        ]
        errors = []
        for command in cleanup:
            try:
                adb(*command)
            except (OSError, RuntimeError) as error:
                errors.append(str(error))
        if errors:
            raise RuntimeError("Device cleanup: " + "; ".join(errors))


if __name__ == "__main__":
    main()
