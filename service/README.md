# TogetherKeep 协作服务

三端连接同一个服务地址。使用 Python 3.8 或更高版本和标准库 SQLite。在项目根目录启动本机开发服务。

```sh
python3 service/server.py
```

默认监听 `127.0.0.1:8787`。iOS 模拟器使用 `http://127.0.0.1:8787`，Android 官方模拟器使用 `http://10.0.2.2:8787`。多台真机调试时，在同一可信局域网用以下命令启动，再在三个客户端的登录页填写电脑的局域网地址，例如 `http://192.168.1.23:8787`。设备上的 127.0.0.1 指向设备自身。

```sh
python3 service/server.py --host 0.0.0.0 --port 8787
```

`GET /health` 返回 `{"status":"ok"}`。默认数据库在 `service/data/togetherkeep.sqlite3`，可用 `--db 路径` 指定位置。重启服务保留账号、成员、事项和提交回执。外网部署应由 HTTPS 反向代理终止 TLS，客户端填写 HTTPS 地址。

## 数据和请求

接口使用 UTF-8 JSON。注册和登录提交 `username` 和 `password`，用户名 1–40 字符，密码 6–128 字符。返回 `token` 和 `user:{id,name}`。其余请求使用 `Authorization: Bearer <token>`。ID 为字符串。令牌有效期 30 天，退出登录会撤销本次会话及其编辑锁。

| 方法和路径 | 请求字段 | 成功响应 |
| --- | --- | --- |
| POST /register、POST /login | username, password | token, user |
| GET /state | 无 | user, todos |
| GET /me | 无 | user: id, name, avatar, gender |
| PATCH /me | name、avatar、gender（均可省略） | user: id, name, avatar, gender |
| GET /users/{userId}/profile | 无 | user: id, name, avatar, gender |
| GET /users/{userId}/avatar | 无 | JPEG 或 PNG 原始字节 |
| GET /collaborators/recent | 无 | collaborators（最多 20 人） |
| GET /invites | 无 | invites（本人收到且未过期的待确认邀请） |
| POST /todos | title, requestId（可选）, invitees（可选的用户 ID 数组） | id，显式传 invitees 时另返回 invites |
| POST /todos/{id}/invite | 空对象 | code |
| POST /todos/{id}/invites | userId | invite |
| POST /todos/{id}/invites/{inviteId}/withdraw | 空对象 | 空对象 |
| POST /invites/{inviteId}/accept | 空对象 | id |
| POST /invites/{inviteId}/decline | 空对象 | 空对象 |
| POST /join | code | id |
| POST /todos/{id}/remove-member | userId | 空对象 |
| POST /todos/{id}/archive | 空对象 | archivedByMe 为 true |
| POST /todos/{id}/unarchive | 空对象 | archivedByMe 为 false |
| POST /todos/{id}/lock | 空对象 | lease, todo（含获锁时的最新内容） |
| POST /todos/{id}/renew、/todos/{id}/unlock | lease | 空对象 |
| POST /todos/{id}/items | text, requestId | id |
| POST /todos/{id}/edit | itemId, text, version, lease, requestId | 空对象 |
| POST /todos/{id}/edit-title | title, version（获锁时的 titleVersion）, lease, requestId | 空对象 |
| POST /todos/{id}/delete | requestId | 空对象 |
| POST /todos/{id}/delete-item | itemId, requestId | 空对象 |
| POST /todos/{id}/check | itemId, done（布尔值） | 空对象 |
| POST /logout | 空对象 | 空对象 |

每张 Todo 包含 `id,title,titleVersion,ownerId,members,items,lock,createdAt`，另有 `creator,invites,archivedByMe,archivedAt`。成员按加入顺序排列，创建者排第一。每个成员包括 `id,name,avatarUrl,joinedAt`。事项包含 `id,text,done,version,createdAt,creatorId`，按追加顺序排列。`titleVersion` 和事项的 `version` 分别记录标题和正文版本。锁为空或 `{userId,name,mine}`，其中 mine 对应当前登录会话。获取锁返回的 lease 仅持有者使用。邀请码 24 小时有效，一个新成员加入后即作废。

成员编辑标题和正文时竞争同一张 Todo 的租约。成功保存会记录提交回执并释放锁。Todo 和事项的删除分别核对其创建者身份，其他会话持锁期间会暂停删除。删除 Todo 会在同一事务内移除其事项、成员、邀请和租约。服务保留提交回执，相同账号重试同一删除请求时可获得同样的结果。

[共享契约](../contracts/README.md)提供 `GET /state` 的可执行样例、兼容性约定和客户端入口。

`createdAt` 是服务端记录的 Unix 时间戳，单位为毫秒。客户端按设备本地时区显示。启动时服务会自动迁移已有 SQLite 数据库，旧记录的 `createdAt` 为 `null`，客户端也将旧服务响应中缺少该字段的记录显示为创建时间未知。

升级时服务为已有 Todo 设置初始标题版本 1，沿用原有的 `ownerId`。升级前保存的事项没有创建者记录，`creatorId` 保持为空，单独删除这些事项会被拒绝。旧客户端仍可按原有方式同步与编辑事项。更新顺序为共享服务、三端应用，客户端通过快照的 `titleVersion` 判断服务是否支持标题编辑及 Todo 删除。

三端把 `/invite` 返回的 16 位大写十六进制邀请码编码为二维码，格式为 `togetherkeep://invite/<code>`。加入页识别此格式后回填邀请码，用户确认时向当前登录的服务发送 `POST /join`。扫码与手动输入共用同一份邀请。

旧接口错误返回 `{"error":"可展示的中文提示"}`（协作端点正文超限的 413 例外，会额外带 `code`）。401 要求重新登录，403 表示没有该清单权限，409 表示版本、租约、操作 ID 冲突或加入清单时成员已满，423 表示清单被占用。创建 Todo 时传入 `requestId`，以及新增和编辑事项时，服务均按账号和 `requestId` 记录提交回执。重试使用相同请求 ID 和业务内容。

## 定向邀请与归档

[v1.0 接口契约](../contracts/collab-invite-archive-v1.md)列出完整字段和规则。创建者可原子创建清单并邀请最多 50 个用户 ID，重复 ID 去重。传入自己或不存在的用户会回滚整个创建请求。待确认邀请 24 小时有效，重复发送刷新同一条邀请。收到的邀请仅显示清单 ID、标题和邀请人。接受后才可读取清单中的事项。拒绝记录留在清单快照中，撤回后记录从双方列表消失。撤回 `pending` 邀请不看是否过期，一律删除该行并返回 200；已拒绝、已接受或不存在返回 404 `invite_not_found`。链接码 `/join` 成功后会把该用户在这张清单下的定向邀请置为 accepted（不限原状态与是否过期），因此过期定向邀请经扫码入会后创建者快照不再显示 `expired`。每张清单的 50 个成员名额含创建者，待确认邀请不占名额。满员时拒绝发送和加入，保留已有待确认邀请。

`GET /collaborators/recent` 按最近共同清单的创建时间降序返回当前共同成员，去重并排除本人。归档按账号保存，归档后的清单仍使用完整快照，勾选、编辑和删除沿用原有权限。

新增接口及显式传入 `invitees` 的创建请求同时返回 `error` 和 `code`。重复接受、拒绝、归档与取消归档按契约返回成功。协作端点请求正文超过 256000 字节时会在解析正文前返回 413 `request_too_large`；该 `code` 对旧端点（如 `POST /todos`）也属于纯新增字段，旧错误体仍保留原有 `error`。SQLite 约束冲突统一返回 409 `数据冲突，请重试`，协作端点另带 `code:"request_conflict"`。

| HTTP | code | 情况 |
| --- | --- | --- |
| 400 | bad_request | 参数缺失、类型错误或 invitees 超过 50 项 |
| 400 | invalid_invitee | 创建时含本人或不存在的用户，或单发时目标不存在。响应另含 invalidUserIds |
| 401 | unauthorized | 会话缺失或失效 |
| 403 | forbidden | 缺少清单权限或发送人并非创建者 |
| 404 | invite_not_found | 邀请不存在、不可访问、已撤回或已处理 |
| 404 | avatar_not_found | 头像缺失或不可访问 |
| 404 | not_found | 新端点资源不存在的兜底默认码 |
| 409 | members_full | 发送或接受时清单成员已满 |
| 409 | invite_expired | 邀请已过期 |
| 409 | already_member | 单发邀请的目标已是成员，包括本人 |
| 409 | request_conflict | 创建操作 ID 已用于其他业务内容，或数据约束冲突（如唯一/外键） |
| 413 | request_too_large | 协作端点（POST /todos、/todos/{id}/invites、withdraw、archive、unarchive、/invites/{id}/accept、decline）正文超过 256000 字节，解析前拒绝 |
| 423 | locked | 清单正被其他会话编辑（新端点兜底默认码；锁/编辑旧端点仍只有 error） |
| 503 | service_unavailable | SQLite 暂时无法完成操作 |

### SQLite 升级和旧客户端

启动时幂等创建 `member_joined`、`todo_archives`、`targeted_invites` 及索引，并在同一迁移事务内幂等清理三张表中 `todo` 已不在 `todos` 里的孤儿行。已有成员的 `joinedAt` 为 `null`，已有清单初始无归档和定向邀请。新服务删除清单时清理三张表的关联行，移除成员时清理该成员对应的行。

回滚到升级前的服务时，`members` 仍为两列，旧版插入、更新和查询可以继续使用。旧版删除清单只删旧表，可能留下新表中的孤儿行；再次升级（启动新服务）时会立即物理清理这些孤儿行，旧版加入且缺少记录的成员继续显示 `joinedAt: null`。

旧客户端可继续发送原有请求。旧版创建成功时只返回 `id`，旧版扫码加入满员时收到 409 和中文 `error`。旧版客户端按原规则读取快照并忽略新增字段。新客户端连接旧服务时应接受新增字段缺失。

## 本人资料

`GET /me` 和 `PATCH /me` 按 Bearer 会话定位本人。保存时只提交改动字段，省略的字段保留，空对象读取当前值。提交其他字段返回 400。整次保存使用一个事务，任一字段无效则保留原值。取消编辑时客户端无需发请求。

- `name` 去掉首尾空白后须为 1–40 个 Unicode 字符。登录继续使用注册用户名。登录响应、`GET /state` 的本人姓名及原有 Todo 成员和锁持有者姓名展示使用显示姓名。
- `gender` 可为 `male`、`female`、`other` 或 `null`。
- `avatar` 可为 `null`，或使用 `data:image/jpeg;base64,`、`data:image/png;base64,` 开头的数据 URL。服务检查 Base64 和对应文件签名。解码上限为 256 KiB，超限返回 413。该接口请求正文上限为 360000 字节。

历史账号沿用注册姓名，头像和性别默认为 `null`。启动时 SQLite 自动创建资料表，已有账号按需写入。注册、登录和状态接口保持原有响应结构。运行新客户端前先升级共享服务。

`GET /users/{userId}/profile` 用于读取协作成员的姓名、头像和性别。调用者与目标必须当前至少共享一张 Todo。共同成员关系和资料在同一 SQLite 快照中读取。无共同 Todo 或目标不存在均返回 `404 {"error":"资料不存在"}`。凭据缺失或失效时返回 `401 {"error":"请重新登录"}`。资料响应带 `Cache-Control: no-store`。成员路径只读，本人通过 `GET /me` 和 `PATCH /me` 读取和更新自己的资料。

`GET /users/{userId}/avatar` 需 Bearer 会话。调用者可读取自己、当前共同成员，或与自己存在有效待确认定向邀请的用户的头像。成功响应带 `Cache-Control: private, max-age=300` 和 `ETag`；请求带 `If-None-Match` 且与当前 `ETag` 匹配时返回 304，无正文，仍带 `ETag` 与 `Cache-Control: private, max-age=300`，客户端可继续使用缓存。头像 URL 为相对路径，缺少头像时为 `null`。资料接口仍返回内联 data URL。

## 验证

```sh
python3 -m unittest discover -s tests -p 'test_*.py' -v
```

协作测试启动临时 HTTP 服务和独立 SQLite 文件，覆盖编辑锁、提交回执、邀请状态、满员并发、归档隔离、头像权限（含 ETag/304）、错误码兜底与数据库升级、回滚、再升级、启动清理孤儿行，以及过期邀请扫码入会和撤回。
