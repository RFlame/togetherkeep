# TogetherKeep iOS 架构

`TogetherApp` 注入共享服务仓库。SwiftUI 的面板、详情、编辑与成员页观察同一个 `TodoListModel`。应用回到前台即读取最新状态，进入后台时停止轮询及续租。

`TodoRepository` 描述账号、Todo、成员、事项、编辑锁与草稿操作。`ServiceTodoRepository` 通过 URLSession 访问共享服务，以 Keychain 存储会话凭证，以账号及服务地址区分阅读缓存与编辑草稿。

编辑已有事项前须获得 Todo 锁。编辑提交携带条目版本、租约及请求 ID。提交结果未知时保留原请求内容重试。租约失效后重新获取锁，原版本与当前版本不同则展示服务端正文，由使用者确认草稿后保存。
