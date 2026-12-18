# 相互记 · 三端源码全量审计

**2026-12-16 · dev · 1d72725 + 本地工作区**

[打开可筛选矩阵](feature-matrix.html)　[查看 Markdown 矩阵](feature-matrix.md)　[差异与优先顺序](differences.md)　[复验计划和用例反查](test-plan.md)

本轮覆盖 Android、iOS、HarmonyOS 的 28 个生产业务源文件，共 7,922 行。合并当前 [PRD](../../../docs/PRD.md)、[设计](../../../docs/DESIGN.md)、决策、契约、[26 条业务验收用例](../../../acceptance/README.md) 与各端独立提取的行为。按职责拆出 **125 行客户端判断和 18 行共享服务规则**。这是一次全量静态扫描，UI 和设备运行状态均为 **NOT RUN**。

## 如何看矩阵

点击顶部结论卡片可筛选。选平台后再选实现状态，可查看某一端的具体缺口。搜索框支持本次编号、业务词、用例编号与源文件名。勾选「展开源码证据」查看具体行号和文件路径。源码路径相对于本次报告，移动文件或更新源码后请重新生成。

| 分类 | 行数 | 解释 |
|---|---:|---|
| 符合目标 | 89 | 三端源码能追踪到满足该行条件的链路，尚未运行 |
| 跨端差异 | 22 | 同一目标出现不同实现结果或部分端有缺口 |
| 共同偏差 | 2 | 已过期邀请缺撤回入口、详情勾选声明尺寸小于设计目标 |
| 待核 | 4 | 需要设备、运行时或链路时序证据 |
| 观察 | 8 | 由源码反向提取，记录实际行为或实现选择，未判产品缺陷 |
| 服务端 | 18 | 三端均标不适用，依据共享后端源码单列。S12 有规则冲突 |

125 行中，操作记录 11 行含 10 行跨端差异。卡片数量和入口 2 行共用一个上限。不能把行数当作独立缺陷数，也不能把状态占比当作产品完成率。

| 客户端 | 已实现 | 部分实现 | 未实现 | 实现差异 | 待确认 | 合计 |
|---|---:|---:|---:|---:|---:|---:|
| Android | 102 | 2 | 13 | 4 | 4 | 125 |
| iOS | 113 | 4 | 1 | 3 | 4 | 125 |
| HarmonyOS | 100 | 4 | 11 | 6 | 4 | 125 |

“已实现”只描述本行行为的静态证据，观察项也记录已存在的代码路径。“部分实现”有可达路径但缺少某个分支。“未实现”已反查对应入口和上下游。“实现差异”有足够证据表明具体行为或参数偏离目标。“待确认”保留证据不足的结论。平台不同的原生控件或系统能力按相同业务目标核对。

## 范围与快照

| 平台 | 文件与行数 | 配置版本 | 生产入口 |
|---|---|---|---|
| Android | 8 个 Kotlin 文件，2,478 行 | [默认 1.0 (1)，Gradle 可覆盖](../../../TogetherKeepAndroid/app/build.gradle.kts#L6) | MainActivity → TodoListViewModel → AndroidTodoRepository |
| iOS | 10 个 Swift 文件，2,964 行 | [1.0 (1)](../../../TogetherKeepiOS/TogetherKeepiOS.xcodeproj/project.pbxproj#L192) | TogetherApp → TodoListModel → ServiceTodoRepository |
| HarmonyOS | 10 个 ArkTS 文件，2,480 行 | [1.0.0 (1000000)](../../../TogetherKeepHarmony/AppScope/app.json5#L5) | EntryAbility → Index → TodoListModel → LocalTodoRepository |

- Git 基准为 `1d72725f1b6f70b621ded5dcbdd9342f0bb4a00d`。读取本地鸿蒙 AppScope、TodoListScreen.ets 及尚未提交的验收目录和 UI 规范。源码与验收标准独立取证，没有从既有测试结果或 PRD 历史进度继承结论。
- 本次检查生产入口、状态模型、仓储、接口、分支、布局声明及关键资源。检查共享服务的直接业务路径，内部测试分发、第三方库内部实现、签名、构建缓存、测试替身及运维部署不在范围内。图标只核对配置引用。未解析包体，版本为源码配置，不能推断设备版本。
- 全量指三端业务源码目录和需求范围均已纳入。没有证明所有组合路径都可达或所有视觉细节已一致。实际命中、读屏、动画、缓存、网络时序、扫码效果、数据库升级与在用服务返回需独立验证。
- [输入摘要](inputs.json) 记录本批次 94 个文件的工作区字节 SHA-256 与行数。[输入变化](input-changes.json) 记录审计中验收库更新及补充的图标和名称资源。业务源码内容未变。再次执行应从源码重建每一格，历史快照只用于比较。
- [本次矩阵数据](scan.json) 可独立检查。Skill 附带的渲染工具只校验定位、聚合与排版，不会从关键词自行推断实现状态。报告没有引入新控件标识，也未改动客户端、后端或验收用例。

## 需求与源码覆盖

[PRD 第 9 节](../../../docs/PRD.md#L285) 共 13 项核心验收，按仓库映射核对如下。每项仅列代表性的矩阵行，完整关联见复验计划。

| 验收 | 业务目标 | 代表行 |
|---|---|---|
| 9.1 | 个人清单与多行正文 | B01、T01、T02 |
| 9.2 | 预览、勾选与切换 | B18、B19、T04、T05 |
| 9.3 | 个人隔离与手输加入 | A12、Q06、S04 |
| 9.4 | 抢锁与接手 | T07、T09、Y02、S03 |
| 9.5 | 失锁与草稿冲突 | T13–T15 |
| 9.6 | 请求去重与移除成员 | T03、I14、S04、S13 |
| 9.7 | 真实扫码与邀请码失效 | Q01–Q06、S07 |
| 9.8 | 多选定向邀请与隔离 | I01–I03、I07、I08 |
| 9.9 | 拒绝、重邀、撤回、过期 | I09–I12、S08、S10–S12 |
| 9.10 | 个人归档与来源恢复 | D01–D04、S18 |
| 9.11 | 标题版本、锁和删除权限 | T10、T15、D05–D09 |
| 9.12 | 资料与头像 | P01–P09 |
| 9.13 | 操作历史、去重与删除 | R01–R11、S14–S16 |

下表从矩阵引用反查各端生产源码。行数含空行和注释，关联数只表示引用该文件的矩阵行数。

| 平台 | 生产源码 | 行数 | 关联数 |
|---|---|---:|---:|
| Android | [MainActivity.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/app/MainActivity.kt) | 25 | 2 |
| Android | [AndroidTodoRepository.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/data/AndroidTodoRepository.kt) | 352 | 53 |
| Android | [TodoRepository.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/domain/TodoRepository.kt) | 87 | 12 |
| Android | [InviteQr.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/presentation/InviteQr.kt) | 97 | 5 |
| Android | [ProfileScreen.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/presentation/ProfileScreen.kt) | 231 | 4 |
| Android | [TodoCollaboration.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/presentation/TodoCollaboration.kt) | 414 | 25 |
| Android | [TodoListScreen.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/presentation/TodoListScreen.kt) | 794 | 75 |
| Android | [TodoListViewModel.kt](../../../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/presentation/TodoListViewModel.kt) | 478 | 56 |
| iOS | [TogetherApp.swift](../../../TogetherKeepiOS/Sources/App/TogetherApp.swift) | 10 | 1 |
| iOS | [LocalTodoRepository.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Data/LocalTodoRepository.swift) | 274 | 40 |
| iOS | [TodoRepository.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Domain/TodoRepository.swift) | 269 | 15 |
| iOS | [CollaborationViews.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/CollaborationViews.swift) | 373 | 20 |
| iOS | [InviteQRCode.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/InviteQRCode.swift) | 29 | 2 |
| iOS | [InviteScanner.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/InviteScanner.swift) | 183 | 2 |
| iOS | [ProfileScreen.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/ProfileScreen.swift) | 128 | 4 |
| iOS | [TodoDisplayOrder.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/TodoDisplayOrder.swift) | 48 | 5 |
| iOS | [TodoListModel.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/TodoListModel.swift) | 653 | 62 |
| iOS | [TodoListScreen.swift](../../../TogetherKeepiOS/Sources/Features/Todos/Presentation/TodoListScreen.swift) | 997 | 81 |
| HarmonyOS | [EntryAbility.ets](../../../TogetherKeepHarmony/entry/src/main/ets/entryability/EntryAbility.ets) | 13 | 1 |
| HarmonyOS | [AvatarCache.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/data/AvatarCache.ets) | 96 | 1 |
| HarmonyOS | [LocalTodoRepository.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/data/LocalTodoRepository.ets) | 203 | 30 |
| HarmonyOS | [InviteQRCode.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/domain/InviteQRCode.ets) | 12 | 1 |
| HarmonyOS | [TodoRepository.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/domain/TodoRepository.ets) | 83 | 6 |
| HarmonyOS | [AvatarImage.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/presentation/AvatarImage.ets) | 75 | 1 |
| HarmonyOS | [CollaborationLine.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/presentation/CollaborationLine.ets) | 164 | 7 |
| HarmonyOS | [TodoListModel.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/presentation/TodoListModel.ets) | 795 | 75 |
| HarmonyOS | [TodoListScreen.ets](../../../TogetherKeepHarmony/entry/src/main/ets/features/todos/presentation/TodoListScreen.ets) | 1009 | 87 |
| HarmonyOS | [Index.ets](../../../TogetherKeepHarmony/entry/src/main/ets/pages/Index.ets) | 30 | 2 |
