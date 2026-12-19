# 相互记 · 登录与注册修复复验

**最终通过 6 / 6，全部 100 分，无未评分项。** 2026-12-19，TogetherKeep `dev` 分支 `0be4acb` 加本地三端修复。仅验收浅色竖屏、未登录、键盘收起的登录与注册空表单。未提交账号或密码，未测试登录注册业务、异常态、深色、键盘、触控热区或真机。

[最终图文报告](round2/report.html) · [修复首轮报告](round1/report.html) · [修复前报告](../visual-20261219-0940/reuse/report.html) · [设计稿对照表](../../docs/visual-pages.md)

![最终得分](scores.png)

## 修复与复验

| 平台 | 修复前登录 / 注册 | 第一轮 | 最终 | 实测密码框高度 / 框底至分隔线留白 |
| --- | --- | --- | --- | --- |
| Android | 98 / 98 | 98 / 98 | 100 / 100 | 41.9 dp / 4.2 dp |
| HarmonyOS | 98 / 98 | 100 / 95 | 100 / 100 | 42.3 vp / 4.0 vp |
| iOS | 98 / 98 | 100 / 100 | 100 / 100 | 42.0 pt / 4.0 pt |

设计输入框高 42，框底至分隔线间距为 4。三端单独处理认证表单间距与输入框边框，触控区域按 44 布局。Android 2.625 倍下 4 dp 为 10.5 px，实际间距 11 px。允许系统字体和物理像素取整，应用名按项目中文规则验收。100 分表示未发现可扣分差异。

首轮 Android 主按钮上沿约 423.6 dp，第二轮计入 Material 触控内边距后约 420.2 dp。首轮鸿蒙切换注册时提示未更新，改回两个条件分支后确认显示「密码（至少 6 个字符）」。iOS 首轮两项满分，最终轮重新采集同一构建的两张截图。

## 复用与取证

两轮均由 `mobile-ui-visual` 直接按 `AUTH-LOGIN`、`AUTH-REGISTER` 准备。未执行盘点或设计导出。两次待盘点行数为 0。核对[准备前](round2/before.json)与[准备后](round2/after.json)，对照表、JSON 索引和六张设计图的 SHA-256 和修改时间与修复前一致。每轮均重新进入页面并截图。每页每端仅 100 分通过。

- [最终原图、测量和哈希](round2/evidence.json) · [几何测量明细](round2/geometry.json) · [原始评分输入](round2/pages.json) · [HTML 加载与叠图检查](verification.json)
- [Android 构建及单元测试](round2/android-build.log)通过，26 项单元测试。Android 17 Medium Phone 已覆盖安装并冷启动。
- [鸿蒙构建](round2/harmony-build.log)通过，存在 33 条 ArkTS 警告。Mate 90 Pro 模拟器使用未签名调试包。第二轮升级后首次启动未保持前台，重新启动确认 EntryAbility 在前台后取证。
- Windows 本地 iOS 检测会提示需要 macOS。使用项目远程 Mac 的 [Xcode 26.3 构建](ios-build.txt)及专用 iPhone 17 Pro 模拟器，核对 Swift 文件与本机一致。[独立 XCUITest 采集](round2/ios-test.log)确认登录及切换后的提交文案。
- 已关闭本轮启动的 Android 与鸿蒙模拟器，保留修复后的调试包。已删除本轮专用 iOS 模拟器和临时工程。未操作其他设备或线上数据。

## 归档说明

构建和检测记录中的本地路径已简化。verification.json 保留 Windows 原始 HTML 的校验值，reportSha256LF 用于核对 Git 仓库中采用 LF 换行的 HTML 文件。
