# HarmonyOS 实现

`pages/Index.ets` 在窗口中创建仓库和页面模型，同步轮询随前台生命周期启动、暂停。

| 目录 | 职责 |
| --- | --- |
| `features/todos/domain` | Todo、事项、会话、编辑草稿和服务契约 |
| `features/todos/data` | NetworkKit JSON 请求、Asset Store 登录令牌、Preferences 视图偏好、应用私有目录下按服务及账号隔离的清单缓存和草稿 |
| `features/todos/presentation` | ArkUI 面板、详情、编辑、只读、成员视图，创建者行与协作者头像组、看板级长按操作面板，前台轮询、编辑租约、版本比对和重试 |

后端决定权限和租约归属，`lock.mine` 仅表示当前登录会话持锁。客户端保存获取锁时返回的事项版本；恢复后用该版本核对内容。新增和修改使用随机请求 ID，将待确认提交与正文写入本机草稿。缓存和草稿使用临时文件重命名进行替换。令牌由 Asset Store 保存，业务数据在应用沙箱内按服务和用户隔离。

完整接口见 [协作服务](../service/README.md)。
