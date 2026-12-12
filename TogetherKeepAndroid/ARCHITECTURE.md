# Android 客户端架构

`MainActivity` 组装仓库和 ViewModel，并按前后台生命周期启动和停止同步。`TodoListScreen` 由同一个快照渲染卡片、列表、详情、成员和编辑页面。详情和卡片使用相同的勾选操作。卡片与列表行共用一个 `BoardPressState`：长按识别只负责原地高亮与触觉反馈，不消费任何指针事件，卡片自身与勾选框的点击都要经过 `BoardPressState.tap`，因此滚动、左滑删除和普通点击都不受影响，被取消的长按也不会把后续点击变成弹面板。整个看板只挂一个 `BoardActionPanel` 节点，标题与动作都按被按下清单的 id 重新解析。

`TodoListViewModel` 串行提交与刷新，管理锁、续期、错误恢复、显式冲突确认与草稿；创建者判定（`isMine` / `creatorName`）与归档来源的读写也在这一层，删除清单与移除本人成员时清理本机归档来源。`AndroidTodoRepository` 在 I/O 调度器上运行 HTTP 请求。成功写入后各视图读取新的服务器快照。草稿持久化版本、租约和请求 ID，提交结果不明时可以重复确认同一操作。启动依赖和构建步骤见 [README](README.md)。
