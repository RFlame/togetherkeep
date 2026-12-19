# 相互记 · 登录与注册视觉验收

2026-12-19 · TogetherKeep dev `0be4acb` · mobile-ui-visual `fe287cb`。**设计稿对照表复用成功，视觉验收未通过。** 两轮各 6 项，全部已评分，每项 98 分。仅 100 分通过。

[首轮报告](first/report.html) · [复验报告](reuse/report.html) · [设计稿页面功能对照表](../../docs/visual-pages.md) · [复用校验数据](verification.json)

## 视觉差异

登录和注册共用同一表单布局。主稿的密码框高 42，底边到分隔线间距为 4 个逻辑单位。按内容区的横向像素变化测量，再按各端密度换算。下表为两次实测共同结果，每页每端将同组布局偏差合并扣 2 分。

| 平台 | 登录 | 注册 | 密码框高 | 框底至分隔线 |
| --- | --- | --- | --- | --- |
| Android | 98 | 98 | 约 44.2 dp | 约 9.9 dp |
| HarmonyOS | 98 | 98 | 约 44.3 vp | 约 12.0 vp |
| iOS | 98 | 98 | 约 45.3 pt | 约 8.4 pt |

已核对登录与注册选中态、用户名、密码长度提示、同步服务、服务地址和主按钮文案。按[项目规范](../../docs/DESIGN.md)接受中文应用名与系统字体。范围限浅色竖屏空表单，未提交登录或注册，未验证真实账号、异常提示、键盘弹出态及深色模式。

![复验报告中的登录页与标注](review.png)

## 复用验证

1. 首轮按 [交互稿](../../design/todo-ui-design.html) 的 `authView()` 导出同状态的三端内容区设计图。以 [reviewed.json](reviewed.json) 生成 [项目索引](../../docs/visual-pages.json)。两行分别是 `AUTH-LOGIN` 和 `AUTH-REGISTER`。
2. 第二轮只按两个编号运行 `catalog.py --page AUTH-LOGIN AUTH-REGISTER --platforms Android HarmonyOS iOS --live --target Android=emulator-5554 --target HarmonyOS=127.0.0.1:5557 --out test-results/visual-20261219-0940/reuse/pages.json`。未执行 `--update`，未重新遍历画板或导出设计图。[第一次准备](first/preflight.json)和[第二次准备](reuse/preflight.json)的待盘点项均为空。
3. [复用前](reuse/before.json)与[复用后](reuse/after.json)比较 Markdown、JSON 和六张基准图，八个文件的 SHA-256 与最后修改时间一致。[新批次骨架](reuse/plan.json)没有旧截图、分数或扣分清单。
4. 分别重新进入两个页面并抓取原生截图。[首轮证据](first/evidence.json)与[复验证据](reuse/evidence.json)记录实际采集时间、原图校验值和测量结果。两轮时间不同，扣除系统栏后六组内容像素均一致。iOS 原图本身相同，可从两个批次的 XCUITest 附件编号和时间核实独立采集。校验数据中的 `diffBox: null` 表示两轮应用内容无不同像素，不表示与设计稿相同。

## 执行及清理

- 本机 Windows 使用 Python 3.12.10、Pillow 13.0.0。默认 PATH 未找到 SDK，本轮通过进程级 ANDROID_HOME 和 DEVECO_HOME 定位 D 盘工具。Android 17 Medium Phone API 37 和鸿蒙 Mate 90 Pro 7.0.0.130 复用模拟器已安装应用，未核实安装包与当前源码逐字节一致。未操作实体手机。
- Windows 本机的 iOS 检测记录为不可用。项目远程 Mac 上另行验证了 [iOS 目标](reuse/ios-preflight.txt)，使用 Xcode 26.3、iPhone 17 Pro、iOS 26.3 和当前提交的客户端代码。首次静态文字定位失败，改用提交按钮文案与实图核对。取证使用完整资源构建。[首轮日志](first/ios-test.log)与[复验日志](reuse/ios-test.log)均记录了登录、切换注册与截图。测试脚本执行成功只表示取证完成。
- 已核对两份离线 HTML 共 12 项评分、图片加载、标注联动和叠图。Android、鸿蒙切回登录页后停止应用并关闭本轮模拟器。iOS 专用模拟器和远程临时构建目录已移除。未改动客户端、交互稿或业务数据。

## 归档说明

构建和检测记录中的本地路径已简化。verification.json 保留 Windows 原始 HTML 的校验值，reportSha256LF 用于核对 Git 仓库中采用 LF 换行的 HTML 文件。
