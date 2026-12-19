# TogetherKeep 共享契约

> 关系协作首版的 [V2 接口提案](relationship-v2.md)待实现。新旧协议的启用顺序见[统一切换方案](../docs/RELATIONSHIP_TECH_PLAN.md#release)，开发和联调见[任务表](../docs/RELATIONSHIP_TASKS.md)。

[服务接口说明](../service/README.md#数据和请求)记录现有 HTTP API。[v1.0 共享后端契约](collab-invite-archive-v1.md)定义定向邀请、归档、最近协作人、头像，以及按码预览 `POST /invites/preview`（严格只读，不消耗邀请码）和清单的永久归类字段 `scopeKind`；[事项操作记录契约](check-records-v1.md)定义事项快照新增的 `lastRecord`、`recordCount` 与 `GET /todos/{id}/records`。跨端样例覆盖三端登录后同步清单的 `GET /state` 成功响应。

- [当前响应样例](state/example.json)包含一个用户、一个 Todo 和一条多行事项，事项带一条操作记录。该 Todo 已发出定向邀请，`scopeKind` 为 `standalone`。ID 是不透明字符串。示例状态未持有编辑锁，`lock` 为 `null`。
- [服务测试](../tests/test_collaboration.py)启动临时 HTTP 服务和 SQLite 数据库，创建样例数据并对照响应中的字段、JSON 类型和值。现有协作测试另行验证编辑锁及旧数据库迁移；[操作记录测试](../tests/test_check_records.py)验证记录的写入、快照字段、历史端点、权限与删除；[预览与归类测试](../tests/test_invite_preview.py)验证预览的响应形状、只读性、错误码，以及永久归类、删除清理、启动回填和分批处理。
- [iOS 解码测试](state/StateContractTests.swift)使用应用现有的 `BoardState` 模型读取同一份样例，也验证未知字段、`createdAt` 缺失和 `null`，以及 `lastRecord`、`recordCount` 缺失时按没有记录处理。Android 的 JSON 转换在 [AndroidTodoRepository.kt](../TogetherKeepAndroid/app/src/main/java/com/togetherkeep/android/features/todos/data/AndroidTodoRepository.kt)，HarmonyOS 的响应类型与读取逻辑在 [TodoRepository.ets](../TogetherKeepHarmony/entry/src/main/ets/features/todos/domain/TodoRepository.ets) 和 [LocalTodoRepository.ets](../TogetherKeepHarmony/entry/src/main/ets/features/todos/data/LocalTodoRepository.ets)。Android 的 CI 验证编译，HarmonyOS 需按端侧说明构建。当前样例没有 Android 或 HarmonyOS 运行时解码测试。

## 兼容性与维护

在当前响应中保留样例字段的名称、JSON 类型和含义。允许服务增加字段，消费者应忽略不识别的字段。Todo 和事项的 `createdAt` 由服务以 Unix 毫秒整数返回，迁移记录的值可以为 `null`。面向旧服务的客户端还需接受该字段缺失，并按创建时间未知处理。ID 比较使用原字符串。涉及破坏性字段变更时，先决定如何让新旧服务和客户端并行工作，再调整现有字段的使用方式。

修改 `/state` 时，以服务行为和三个消费者为准，在同一个变更中维护样例、行为测试和受影响的客户端。更新服务其他路由时维护[现有接口说明](../service/README.md#数据和请求)与对应服务测试。

在仓库根目录运行服务测试。

```sh
python3 -m unittest discover -s tests -p 'test_*.py' -v
```

在 macOS 上用 Xcode 工具链验证共享样例的解码，无需启动模拟器。

```sh
swiftc -parse-as-library \
  TogetherKeepiOS/Sources/Features/Todos/Domain/TodoRepository.swift \
  contracts/state/StateContractTests.swift -o /tmp/togetherkeep-state-tests
/tmp/togetherkeep-state-tests contracts/state/example.json
```
