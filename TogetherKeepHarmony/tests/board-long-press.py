"""HDC integration test. Start on the Chinese board with one uniquely named,
unlocked, unarchived list owned by the isolated test user. No data is changed.
Run: python tests/board-long-press.py 127.0.0.1:5557 周末采购
"""
import argparse
import json
import re
import subprocess
import time
import uuid
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("target")
parser.add_argument("title")
parser.add_argument("--bundle", help="Override the bundle name in AppScope/app.json5")
args = parser.parse_args()
if not args.bundle:
    config = Path(__file__).resolve().parents[1] / "AppScope" / "app.json5"
    args.bundle = json.loads(config.read_text(encoding="utf-8-sig"))["app"]["bundleName"]


def shell(command):
    result = subprocess.run(["hdc", "-t", args.target, "shell", command],
                            check=True, timeout=12, capture_output=True)
    return result.stdout.decode("utf-8")


def texts(node):
    attrs = node["attributes"]
    if attrs.get("text"):
        yield attrs["text"], attrs["bounds"]
    for child in node.get("children", []):
        yield from texts(child)


def layout():
    path = "/data/local/tmp/press-" + uuid.uuid4().hex + ".json"
    try:
        shell("uitest dumpLayout -p " + path)
        return list(texts(json.loads(shell("cat " + path))))
    finally:
        shell("rm -f " + path)


def activate(nodes, label, gesture="click"):
    matches = [bounds for text, bounds in nodes if text == label]
    assert len(matches) == 1, "Expected a unique control on the current screen"
    left, top, right, bottom = map(int, re.findall(r"\d+", matches[0]))
    shell(f"uitest uiInput {gesture} {(left+right)//2} {(top+bottom)//2}")
    time.sleep(0.6)
    return layout()


def test_board():
    assert "emulator" in shell("param get const.product.model").lower()
    assert args.bundle in shell("aa dump -a")
    nodes = layout()
    assert "列表" in dict(nodes) and "卡片" in dict(nodes) and "取消" not in dict(nodes)
    for mode in ("卡片", "列表"):
        nodes = activate(nodes, mode)
        panel = activate(nodes, args.title, "longClick")
        labels = [text for text, _ in panel]
        assert {"删除", "取消", "协作", "归档"} <= set(labels) and "＋ 添加事项" not in labels, mode + "未打开菜单"
        assert args.title + " · 更多操作" in labels
        nodes = activate(panel, "取消")
        assert "删除" not in dict(nodes) and "取消" not in dict(nodes)
        detail = activate(nodes, args.title)
        assert "＋ 添加事项" in dict(detail) and "删除" not in dict(detail)
        nodes = activate(detail, "面板" if "面板" in dict(detail) else "‹ 面板")
        print(mode, "长按、取消、短按和返回通过")
    activate(nodes, "卡片")


if __name__ == "__main__":
    test_board()
