# Android 客户端架构

`MainActivity` 组装仓库和 ViewModel，并按前后台生命周期启动和停止同步。`TodoListScreen` 由同一个快照渲染卡片、列表、详情、成员和编辑页面。详情和卡片使用相同的勾选操作。

`TodoListViewModel` 串行提交与刷新，管理锁、续期、错误恢复、显式冲突确认与草稿。`AndroidTodoRepository` 在 I/O 调度器上运行 HTTP 请求。成功写入后各视图读取新的服务器快照。草稿持久化版本、租约和请求 ID，提交结果不明时可以重复确认同一操作。启动依赖和构建步骤见 [README](README.md)。
