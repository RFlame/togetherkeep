from pathlib import Path
import json
here=Path.cwd()
original=json.loads(Path('../visual-20261217-1222/pages.json').read_text('utf8'))
new=json.loads(Path('pages.json').read_text('utf8'))
old={p['title']:p for p in original['pages']}
def score(r):return 100-sum(i['points'] for i in r['issues']) if 'issues' in r else '未评'
def failure(r):return 'issues' in r and (score(r)<90 or any(i['points']==10 for i in r['issues']))
for n in (0,1):
 assert {p['title'] for p in original['pages'] if failure(p['results'][n])} <= {p['title'] for p in new['pages']}
 assert not any(failure(p['results'][n]) for p in new['pages'])
lines=['''# 相互记修复复验

2026 年 12 月 17 日 · dev / a77bb94 加工作区改动 · [原验收报告](../visual-20261217-1222/report.html) · [复验图文报告](report.html)

上次两端各有 11 个状态未通过，鸿蒙长按菜单另外缺图。本次取并集，加长按菜单，共 14 个状态，双端均实测。按原报告 90 分以上（含）且无 10 分关键项的口径，两端各 14/14 达标。当前 mobile-ui-visual 按 100 分判定通过，按该标准两端均为 0/14，图文报告保留所有标注。未复测原报告其余 19 个状态。

|状态|Android 原分 → 复验|鸿蒙原分 → 复验|
|---|---:|---:|''']
for p in new['pages']:
 row=[p['title']]
 for before,after in zip(old[p['title']]['results'],p['results']):
  v=f"{score(before)} → {score(after)}"
  row.append('**'+v+'**' if failure(before) or 'skip' in before else v)
 lines.append('| '+' | '.join(row)+' |')
lines.append('''
加粗项为原报告未通过或未评分项。保留选择协作人、刷新资料及更多操作等现有功能，成员页相应多出操作或间距。其他差异包括导航标题位置、图标和取景框尺寸。

## 鸿蒙长按复现和验证

原版长按约 900 毫秒，松手进入[清单详情](h-old-second.png)。临时跟踪记录了按下与抬起，没有触发长按识别回调。原实现通过普通方法返回手势对象。本地改为在卡片和列表的 .gesture 内直接声明 LongPressGesture 后，500 毫秒左右进入高亮，松手后打开单一底部菜单。已去掉临时跟踪。菜单按所选清单 ID 读标题和执行操作，删除前复查权限和锁状态。

- [卡片](h-menu.png)和[列表](h-listmenu.png)均显示协作、归档、删除和取消。短按仍进入详情。[回归脚本](../../TogetherKeepHarmony/tests/board-long-press.py) · [最终包运行结果](press-final.log)
- [取消归档](h-restore.png)后清单回到全部。[删除确认](h-confirm.png)出现后选择取消，未执行删除。
- 最终包对两张卡片依次操作，先按 Beta 后取消，再按 Alpha 归档。面板只剩 Beta。[查看连续截图](hproof.png)
- [相机权限拒绝](h-denied.png)与[授权预览](h-scan.png)均保留手输入口。[手输](h-manual.png)和[取消](h-cancel.png)均回到加入页。Android 也已核对[取景页](a-scan.png)。未用真机扫描有效二维码。
- 截图按修复过程分批采集，鸿蒙最后一次构建将菜单内容改为一次获取选中清单。最终包再次验证双清单和长短按，未重复采集无改动页面。测试使用本地隔离服务，已清除临时数据与转发，两个模拟器均重装并停留在登录页。

## 本地验证

Android 调试构建及单元测试 26 项通过。鸿蒙调试构建及 Node 测试 37 项通过。git diff --check 无报错。

|模拟器与安装包|版本|SHA-256|
|---|---|---|
|Medium Phone API 37 · com.togetherkeep.android · debug APK|1.0 (1)|0F8C810A7A61728563C49938788659E0E7B2CED82791DC35FC463FEDE13A64DD|
|Mate 90 Pro · com.togetherkeep.hm · 未签名模拟器 HAP|1.0.0 (1000000)|6D5ED30B17754CC5E4BA2F027B8B522EAFE6E9746B8D04FB88D71420595A4AA1|
''')
Path('README.md').write_text('\n'.join(lines),'utf8')

