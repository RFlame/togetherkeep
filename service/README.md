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
| POST /todos | title, requestId（可选） | id |
| POST /todos/{id}/invite | 空对象 | code |
| POST /join | code | id |
| POST /todos/{id}/remove-member | userId | 空对象 |
| POST /todos/{id}/lock | 空对象 | lease, todo（含获锁时的最新内容） |
| POST /todos/{id}/renew、/todos/{id}/unlock | lease | 空对象 |
| POST /todos/{id}/items | text, requestId | id |
| POST /todos/{id}/edit | itemId, text, version, lease, requestId | 空对象 |
| POST /todos/{id}/edit-title | title, version（获锁时的 titleVersion）, lease, requestId | 空对象 |
| POST /todos/{id}/delete | requestId | 空对象 |
| POST /todos/{id}/delete-item | itemId, requestId | 空对象 |
| POST /todos/{id}/check | itemId, done（布尔值） | 空对象 |
| POST /logout | 空对象 | 空对象 |

每张 Todo 包含 `id,title,titleVersion,ownerId,members,items,lock,createdAt`。成员数组含创建者。事项包含 `id,text,done,version,createdAt,creatorId`，按追加顺序排列。`titleVersion` 和事项的 `version` 分别记录标题和正文版本。锁为空或 `{userId,name,mine}`，其中 mine 对应当前登录会话。获取锁返回的 lease 仅持有者使用。邀请码 24 小时有效，一个新成员加入后即作废。

成员编辑标题和正文时竞争同一张 Todo 的租约。成功保存会记录提交回执并释放锁。Todo 和事项的删除分别核对其创建者身份，其他会话持锁期间会暂停删除。删除 Todo 会在同一事务内移除其事项、成员、邀请和租约。服务保留提交回执，相同账号重试同一删除请求时可获得同样的结果。

[共享契约](../contracts/README.md)提供 `GET /state` 的可执行样例、兼容性约定和客户端入口。

`createdAt` 是服务端记录的 Unix 时间戳，单位为毫秒。客户端按设备本地时区显示。启动时服务会自动迁移已有 SQLite 数据库，旧记录的 `createdAt` 为 `null`，客户端也将旧服务响应中缺少该字段的记录显示为创建时间未知。

升级时服务为已有 Todo 设置初始标题版本 1，沿用原有的 `ownerId`。升级前保存的事项没有创建者记录，`creatorId` 保持为空，单独删除这些事项会被拒绝。旧客户端仍可按原有方式同步与编辑事项。更新顺序为共享服务、三端应用，客户端通过快照的 `titleVersion` 判断服务是否支持标题编辑及 Todo 删除。

三端把 `/invite` 返回的 16 位大写十六进制邀请码编码为二维码，格式为 `togetherkeep://invite/<code>`。加入页识别此格式后回填邀请码，用户确认时向当前登录的服务发送 `POST /join`。扫码与手动输入共用同一份邀请。

错误返回 `{"error":"可展示的中文提示"}`。401 要求重新登录，403 表示没有该清单权限，409 表示版本、租约或操作 ID 有冲突，423 表示清单被占用。创建 Todo 时传入 `requestId`，以及新增和编辑事项时，服务均按账号和 `requestId` 记录提交回执。重试使用相同请求 ID 和业务内容。

## 本人资料

`GET /me` 和 `PATCH /me` 按 Bearer 会话定位本人。保存时只提交改动字段，省略的字段保留，空对象读取当前值。提交其他字段返回 400。整次保存使用一个事务，任一字段无效则保留原值。取消编辑时客户端无需发请求。

- `name` 去掉首尾空白后须为 1–40 个 Unicode 字符。登录继续使用注册用户名。登录响应、`GET /state` 的本人姓名及原有 Todo 成员和锁持有者姓名展示使用显示姓名。
- `gender` 可为 `male`、`female`、`other` 或 `null`。
- `avatar` 可为 `null`，或使用 `data:image/jpeg;base64,`、`data:image/png;base64,` 开头的数据 URL。服务检查 Base64 和对应文件签名。解码上限为 256 KiB，超限返回 413。该接口请求正文上限为 360000 字节。

历史账号沿用注册姓名，头像和性别默认为 `null`。启动时 SQLite 自动创建资料表，已有账号按需写入。注册、登录和状态接口保持原有响应结构。运行新客户端前先升级共享服务。

`GET /users/{userId}/profile` 用于读取协作成员的姓名、头像和性别。调用者与目标必须当前至少共享一张 Todo。共同成员关系和资料在同一 SQLite 快照中读取。无共同 Todo 或目标不存在均返回 `404 {"error":"资料不存在"}`。凭据缺失或失效时返回 `401 {"error":"请重新登录"}`。资料响应带 `Cache-Control: no-store`。成员路径只读，本人通过 `GET /me` 和 `PATCH /me` 读取和更新自己的资料。

## 验证

```sh
python3 -m unittest discover -s tests -v
```

协作测试启动临时 HTTP 服务和独立 SQLite 文件，覆盖多个会话同时抢锁、同账号多设备互斥、权限撤销、超时回收、提交重试、内容版本和数据持久化。
