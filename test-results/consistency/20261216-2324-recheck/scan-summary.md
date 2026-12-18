# 相互记三端源码复扫

2026-12-16 23:28（北京时间） · dev @ 1d72725f1b6f70b621ded5dcbdd9342f0bb4a00d · 含未提交改动

[筛选矩阵](feature-matrix.html) · [Markdown](feature-matrix.md) · [逐项变化](changes.md) · [剩余边界](differences.md) · [验收计划](test-plan.md)

| 口径 | 修复前 | 本次 |
|---|---:|---:|
| 客户端行为 | 125 | 126 |
| 符合明确目标 | 89 | 114 |
| 跨端差异 | 22 | 0 |
| 共同偏差 | 2 | 0 |
| 需运行核对 | 4 | 4 |
| 观察 | 8 | 8 |
| 共享服务规则 | 18 | 18 |

原有 125 项中 113 项符合明确目标。新加 R12 记录区样式检查后共 114 项。每一项代表一个行为或边界条件，多个行为可能来自同一处修复。四项待核及八项观察不计入符合项，未将 UI 判为通过。R11 限于能从快照观察的姓名变化。

## 本次检查范围

| 平台 | 生产源码 | 默认版本 | 入口及调用链 |
|---|---:|---|---|
| Android | 8 | 1.0 (1)，构建属性可覆盖 | MainActivity → Compose → TodoListViewModel → AndroidTodoRepository |
| iOS | 10 | 1.0 (1) | TogetherApp → SwiftUI → TodoListModel → ServiceTodoRepository |
| HarmonyOS | 10 | 1.0.0 (1000000) | EntryAbility → Index → ArkUI → TodoListModel → LocalTodoRepository |

- 28 个业务文件共 8,305 行。按生产入口、导航、弹窗及手势、会话与持久化、接口和错误处理检查。三端工程内无其他未归类的生产业务源文件。构建脚本、测试替身、工程生成器及依赖库不计入业务文件。
- 对照 PRD、DESIGN、ADR、操作记录与协作契约、26 个验收用例和共享服务源码，分开核对平台资源及构建配置。复用行为编号和检索定位词，对当前源码重定位并检查调用链，独立判定后再与上批结论比较。
- [输入摘要](inputs.json) 记录 94 个文件的 SHA-256 和行数。[源码索引](source-index.json) 按生产文件列出涉及的检查项。[矩阵数据](scan.json) 提供逐格证据。共 1,534 个不同的文件行位置。报告链接按本批工作区行号生成。
- 相关改动涉及三个客户端及各自测试。工作区另有原有 README、鸿蒙标识与忽略规则、手势类型、验收目录和 UI 自动化资料等变动，未做清理。未改服务、迁移数据、部署、提交或发布。

## 本机验证

| 项目 | 结果 | 限制 |
|---|---|---|
| Android | Debug APK 构建成功，26 项单元测试通过 | 20 项 CollaborationTest，6 项 ProfileTest |
| HarmonyOS | Debug HAP 构建成功，36 项 Node 测试通过 | 含本机临时服务联测，构建存在 ArkTS 警告，未配置签名，产物为 unsigned |
| iOS | 10 个生产与 2 个测试 Swift 文件语法树检查通过 | Windows 未运行 Xcode 编译、类型检查和 XCTest |
| 业务服务 | 37 项协作、邀请归档与操作记录测试重跑通过 | 首次单独运行有一次大头像 413 场景连接中断，重跑通过 |
| 仓库全套 Python | 未全绿 | 57 项首次执行遇 Windows 数据库锁及符号链接问题。临时回收文件句柄并用 Python 调用生成器后，剩余 2 个生成器测试共 4 个失败，均为 Windows 替换已存在目录时拒绝访问。未更改断言或生成器 |
| 报告校验 | 144 行，2,108 处 Markdown 定位链接，HTML 搜索、筛选、证据开关和复位均通过 | 检查报告页面，不代表客户端运行验收 |

复现业务测试可在根目录运行 `python -m unittest discover -s tests -p "test_[ci]*.py"`。Android 在工程目录运行 `gradlew.bat --offline :app:testDebugUnitTest :app:assembleDebug`。鸿蒙使用 DevEco SDK 执行 `hvigorw.bat assembleHap --mode module -p product=default -p buildMode=debug --no-daemon`，模型测试使用 Node 的 test runner 运行 completion-order 与 title-lease 两套测试，启用了本地服务与资料测试。

**三端 UI 验收均为 NOT RUN。** 源码相符不能证明真机触摸、画面、并发和网络时序符合预期。
