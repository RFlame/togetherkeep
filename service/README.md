# TogetherKeep 协作服务

三端连接同一个服务地址。协作 API 使用 Python 3.8 或更高版本和标准库 SQLite；内测分发的私有 S3 兼容对象存储客户端使用 `requirements.txt` 中的 boto3。在项目根目录启动本机开发服务。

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
| POST /todos/{id}/invites | userId 或 username（登录用户名，二选一） | invite |
| POST /todos/{id}/invites/{inviteId}/withdraw | 空对象 | 空对象 |
| POST /invites/{inviteId}/accept | 空对象 | id |
| POST /invites/{inviteId}/decline | 空对象 | 空对象 |
| POST /join | code | id |
| POST /invites/preview | code（请求体只含这一个字段） | kind, todo, inviter, expiresAt, scope, alreadyMember（只读，不消耗邀请码） |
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
| GET /todos/{id}/records | itemId（查询参数） | records（该事项的全部操作记录，按追加顺序） |
| POST /logout | 空对象 | 空对象 |

每张 Todo 包含 `id,title,titleVersion,ownerId,members,items,lock,createdAt`，另有 `creator,invites,archivedByMe,archivedAt,scopeKind`。`scopeKind` 为 `personal` 或 `standalone`，表示这张清单是否已永久归为单独共享。成员按加入顺序排列，创建者排第一。每个成员包括 `id,name,avatarUrl,joinedAt`。事项包含 `id,text,done,version,createdAt,creatorId`，按追加顺序排列，另有 `recordCount` 和 `lastRecord`（最近一条操作记录或 `null`）。`titleVersion` 和事项的 `version` 分别记录标题和正文版本。锁为空或 `{userId,name,mine}`，其中 mine 对应当前登录会话。获取锁返回的 lease 仅持有者使用。邀请码 24 小时有效，一个新成员加入后即作废。

勾选只在事项状态真正变化时追加一条操作记录（操作人、动作、服务端毫秒时间）；目标状态与当前状态相同时不写记录。快照只带每条事项的最新一条记录和总条数，`GET /todos/{id}/records?itemId=…` 返回该事项的全部记录，按追加顺序。操作人姓名在读取时解析，被移除成员的历史记录仍显示其姓名。删除事项或清单时，记录在同一事务内一并删除。规则见[事项操作记录契约](../contracts/check-records-v1.md)。

成员编辑标题和正文时竞争同一张 Todo 的租约。成功保存会记录提交回执并释放锁。Todo 和事项的删除分别核对其创建者身份，其他会话持锁期间会暂停删除。删除 Todo 会在同一事务内移除其事项、成员、邀请和租约。服务保留提交回执，相同账号重试同一删除请求时可获得同样的结果。

[共享契约](../contracts/README.md)提供 `GET /state` 的可执行样例、兼容性约定和客户端入口。

`createdAt` 是服务端记录的 Unix 时间戳，单位为毫秒。客户端按设备本地时区显示。启动时服务会自动迁移已有 SQLite 数据库，旧记录的 `createdAt` 为 `null`，客户端也将旧服务响应中缺少该字段的记录显示为创建时间未知。

升级时服务为已有 Todo 设置初始标题版本 1，沿用原有的 `ownerId`。升级前保存的事项没有创建者记录，`creatorId` 保持为空，单独删除这些事项会被拒绝。旧客户端仍可按原有方式同步与编辑事项。更新顺序为共享服务、三端应用，客户端通过快照的 `titleVersion` 判断服务是否支持标题编辑及 Todo 删除。

三端把 `/invite` 返回的 16 位大写十六进制邀请码编码为二维码，格式为 `togetherkeep://invite/<code>`。加入页识别此格式后只回填邀请码，不自动加入；用户点「查看邀请」时向当前登录的服务发送 `POST /invites/preview`，核对共享范围后再点「仅加入这张清单」才发送 `POST /join`。扫码与手动输入共用同一份邀请。

`POST /invites/preview` 需登录，请求体必须是 JSON 对象且只含字符串字段 `code`（去首尾空白后非空，不超过 128 字符），规范化方式与 `/join` 相同（去首尾空白后转大写）。成功返回 `{"kind":"directCode","todo":{"id","title"},"inviter":{"id","name","avatarUrl":null},"expiresAt","scope":"single","alreadyMember"}`：`todo` 是被邀请的清单，`inviter` 是清单创建者（显示名，`avatarUrl` 固定为 `null`），`expiresAt` 是邀请码到期的 Unix 毫秒整数，`alreadyMember` 表示当前账号是否已是成员。码不存在、已过期、已使用或对应清单不存在时返回 404 `{"error":"邀请码无效或已过期","code":"invite_invalid"}`；缺字段、多字段、类型不对返回 400 `bad_request`；未登录返回 401 `unauthorized`。该接口严格只读：不消耗邀请码、不加成员、不改到期时间、不写任何表，预览后放弃，码仍然可用；拒绝邀请不调用任何接口。接受邀请仍是 `POST /join`，成功返回 `{"id": …}`。

清单在首次成功发出定向邀请（创建时带非空 `invitees`，或 `POST /todos/{id}/invites` 成功）或成功生成邀请码（`POST /todos/{id}/invite`）时永久归为单独共享，快照 `scopeKind` 变为 `standalone`。撤回邀请、被拒绝、邀请或码过期、移除成员、成员退出都不会让它变回 `personal`；发送失败或 `invitees` 为空不改变分类。`POST /todos` 的响应形状不变（仍是 `{"id": …}`）。客户端在 `scopeKind` 存在时以 `scopeKind == "standalone"` 判定 shared，字段缺失（连旧服务）时退回 `members.size > 1`。

旧接口错误返回 `{"error":"可展示的中文提示"}`。401 要求重新登录，403 表示没有该清单权限，409 表示版本、租约、操作 ID 冲突或加入清单时成员已满，423 表示清单被占用。创建 Todo 时传入 `requestId`，以及新增和编辑事项时，服务均按账号和 `requestId` 记录提交回执。重试使用相同请求 ID 和业务内容。勾选不记录提交回执：重复同一目标状态不会改变事项，也就不会追加操作记录。协作接口的错误体另带 `code`，见下文错误码表；旧接口（含 `PATCH /me` 的 413）维持只有 `error`。

## 定向邀请与归档

[v1.0 接口契约](../contracts/collab-invite-archive-v1.md)列出完整字段和规则。创建者可原子创建清单并邀请最多 50 个用户 ID，重复 ID 去重。传入自己或不存在的用户会回滚整个创建请求。待确认邀请 24 小时有效，重复发送刷新同一条邀请。收到的邀请仅显示清单 ID、标题和邀请人。接受后才可读取清单中的事项。拒绝记录留在清单快照中，撤回后记录从双方列表消失。每张清单的 50 个成员名额含创建者，待确认邀请不占名额。满员时拒绝发送定向邀请和接受邀请，保留已有待确认邀请；旧端点 `POST /join` 满员同样返回 409，但错误体只有 `error`，不带 `code`。

撤回 `status='pending'` 的邀请不看是否过期：创建者或任一已接受成员都可撤回，撤回已过期邀请同样返回 200 并删除该行，双方列表随即消失；已拒绝、已接受或不存在返回 404 `invite_not_found`。快照在撤回前仍把过期 pending 显示为 `expired`。任何成功入会路径都会把该用户在该清单下的定向邀请置为 `accepted`：定向邀请过期或已拒绝后，被邀请人再用链接码 `/join` 入会，创建者快照与 `/invites` 都不再显示该邀请，再次邀请返回 409 `already_member`。

`GET /collaborators/recent` 按最近共同清单的创建时间降序返回当前共同成员，去重并排除本人。归档按账号保存，归档后的清单仍使用完整快照，勾选、编辑和删除沿用原有权限。

新增接口及显式传入 `invitees` 的创建请求同时返回 `error` 和 `code`。重复接受、拒绝、归档与取消归档按契约返回成功。

| HTTP | code | 情况 |
| --- | --- | --- |
| 400 | bad_request | 参数缺失、类型错误或 invitees 超过 50 项 |
| 400 | invalid_invitee | 创建时含本人或不存在的用户，或单发时目标不存在。响应另含 invalidUserIds |
| 401 | unauthorized | 会话缺失或失效 |
| 403 | forbidden | 缺少清单权限或发送人并非创建者 |
| 404 | invite_not_found | 邀请不存在、不可访问、已撤回或已处理 |
| 404 | invite_invalid | 按码预览的邀请码不存在、已过期、已使用或对应清单不存在，提示「邀请码无效或已过期」 |
| 404 | avatar_not_found | 头像缺失或不可访问 |
| 404 | not_found | 新端点路径或资源不存在，且无更具体的码 |
| 409 | members_full | 发送定向邀请或接受定向邀请时清单成员已满；旧端点 `/join` 满员只返回 error |
| 409 | invite_expired | 邀请已过期 |
| 409 | already_member | 单发邀请的目标已是成员，包括本人 |
| 409 | request_conflict | 创建操作 ID 已用于其他业务内容，或数据库 UNIQUE/PRIMARY KEY 约束冲突 |
| 413 | request_too_large | 协作端点请求正文超过限制（按路径判定，不解析正文） |
| 423 | locked | 新端点因编辑锁拒绝且无更具体的码 |
| 503 | service_unavailable | 数据库外键/非空/检查约束失败、其他数据库完整性错误，或 SQLite 暂时无法完成操作（服务端记录 stderr） |

旧端点错误体仍只有 `error`。协作端点在正文可解析时按原有规则附带 `code`：`POST /todos` 仅当显式传入 `invitees` 才带 `code`。请求正文超过上限时服务在解析前按路径返回 413 并补 `code:"request_too_large"`；因此未传 `invitees` 的超大 `POST /todos` 也会多出该字段，但 `error` 不变，客户端可安全忽略。`PATCH /me` 等旧端点的 413 以及锁冲突等旧错误仍只有 `error`。数据库 `IntegrityError` 按异常信息区分：`UNIQUE constraint failed` / `PRIMARY KEY` 冲突映射为 409 `数据冲突，请重试`（协作端点带 `code:"request_conflict"`，可重试）；`FOREIGN KEY` / `NOT NULL` / `CHECK` 约束失败及其他完整性问题映射为 503 `数据服务暂不可用，请重试`（协作端点带 `code:"service_unavailable"`）并记录 stderr，视为服务端数据问题。`sqlite3.OperationalError` 同样返回 503；不暴露 500。

### SQLite 升级和旧客户端

启动时幂等创建 `member_joined`、`todo_archives`、`targeted_invites`、`item_records`、`todo_scopes` 及索引。已有成员的 `joinedAt` 为 `null`，已有清单初始无归档和定向邀请。新服务删除清单时清理协作表的关联行（含 `todo_scopes`），移除成员时清理该成员对应的行。启动迁移还会幂等删除四张协作表中 `todo NOT IN (SELECT id FROM todos)` 的孤儿行，把「已是成员」的定向邀请回填为 `accepted`、`responded_at=NULL`，并按历史证据把旧共享清单归为单独共享。归类回填只写入尚无 `todo_scopes` 行的清单，已有行不覆盖；证据任一成立即算：存在创建者以外的成员、存在定向邀请记录、存在邀请码记录、存在非创建者创建的事项、存在非创建者的操作记录。三项清理都按每批 500 行、独立事务循环执行直到完成，避免大库/多实例启动时长时间持锁，并将实际处理数量记录到 stderr；修复后的历史邀请不再出现在快照与 `/invites` 中，再次邀请返回 409 `already_member`。

回滚到升级前的服务时，`members` 仍为两列，旧版插入、更新和查询可以继续使用。旧版删除清单会留下协作新表中的孤儿行；再次升级启动新服务时会被物理清理，旧版加入且缺少记录的成员继续显示 `joinedAt: null`。操作记录表通过外键级联删除，旧版删除事项或清单时同样清理，不留孤儿行。`todo_scopes` 行不会被旧服务改写或删除；回滚期间产生的共享证据在再次升级时由归类回填补上。

旧客户端可继续发送原有请求。旧版创建成功时只返回 `id`，旧版扫码加入满员时收到 409 和中文 `error`。旧版客户端按原规则读取快照并忽略新增字段。新客户端连接旧服务时应接受新增字段缺失。

## 本人资料

`GET /me` 和 `PATCH /me` 按 Bearer 会话定位本人。保存时只提交改动字段，省略的字段保留，空对象读取当前值。提交其他字段返回 400。整次保存使用一个事务，任一字段无效则保留原值。取消编辑时客户端无需发请求。

- `name` 去掉首尾空白后须为 1–40 个 Unicode 字符。登录继续使用注册用户名。登录响应、`GET /state` 的本人姓名及原有 Todo 成员和锁持有者姓名展示使用显示姓名。
- `gender` 可为 `male`、`female`、`other` 或 `null`。
- `avatar` 可为 `null`，或使用 `data:image/jpeg;base64,`、`data:image/png;base64,` 开头的数据 URL。服务检查 Base64 和对应文件签名。解码上限为 256 KiB，超限返回 413。该接口请求正文上限为 360000 字节。

历史账号沿用注册姓名，头像和性别默认为 `null`。启动时 SQLite 自动创建资料表，已有账号按需写入。注册、登录和状态接口保持原有响应结构。运行新客户端前先升级共享服务。

`GET /users/{userId}/profile` 用于读取协作成员的姓名、头像和性别。调用者与目标必须当前至少共享一张 Todo。共同成员关系和资料在同一 SQLite 快照中读取。无共同 Todo 或目标不存在均返回 `404 {"error":"资料不存在"}`。凭据缺失或失效时返回 `401 {"error":"请重新登录"}`。资料响应带 `Cache-Control: no-store`。成员路径只读，本人通过 `GET /me` 和 `PATCH /me` 读取和更新自己的资料。

`GET /users/{userId}/avatar` 需 Bearer 会话。调用者可读取自己、当前共同成员，或与自己存在有效待确认定向邀请的用户的头像。成功响应带 `Cache-Control: private, max-age=300` 和 `ETag`。请求带 `If-None-Match` 时按弱比较解析：头值可为逗号分隔的多个 ETag、每项可带 `W/` 弱前缀，或为 `*`；任一项与当前 `ETag` 匹配即返回 304，无 body，仍带 `ETag` 与 `Cache-Control: private, max-age=300`；不匹配返回 200 和图片。头像 URL 为相对路径，缺少头像时为 `null`。资料接口仍返回内联 data URL。

## 三端内测分发

完整的构建签名、Secrets、发布和真机验收步骤见[内测分发指南](../docs/INTERNAL_DISTRIBUTION.md)。下载安装页位于同一服务的 `/beta`，不上传应用商店或第三方内测平台。

服务通过以下环境变量启用内测分发；未配置对象存储时，既有协作 API 和本机测试不受影响，但发布与下载不可用。

| 环境变量 | 含义 |
| --- | --- |
| `BETA_TESTER_IDS` | 逗号分隔的内测账号 `users.id`；修改后重启服务 |
| `BETA_CI_TOKEN` | 仅发布工作流使用的独立高熵凭据，不是用户 Token |
| `BETA_PUBLIC_BASE_URL` | 当前服务受信任的 HTTPS 外部地址，例如 `https://service.example.com`，用于 iOS OTA manifest |
| `BETA_S3_ENDPOINT` | S3 兼容服务 HTTPS Endpoint；AWS 默认 Endpoint 可留空 |
| `BETA_S3_REGION`、`BETA_S3_BUCKET` | 私有 Bucket 所在区域和名称 |
| `BETA_S3_ACCESS_KEY_ID`、`BETA_S3_SECRET_ACCESS_KEY` | 只能读写指定内测前缀的对象存储凭据 |
| `BETA_S3_PREFIX` | 可选对象前缀，默认 `internal-releases` |

生产镜像启动前执行 `pip install --no-cache-dir -r service/requirements.txt`，并同时部署 `server.py`、`beta.py` 和 `beta_page.html`。Bucket 禁止公开 ACL；生产 Endpoint 与 `BETA_PUBLIC_BASE_URL` 必须使用设备信任的 HTTPS 证书。

内测人员打开 `/beta`，使用现有 TogetherKeep 用户名和密码登录。浏览器会话使用 `__Host-togetherkeep_beta` Cookie，带 `HttpOnly`、`Secure` 和 `SameSite=Strict`，原 App Bearer 会话不变。名单由部署维护者直接配置，没有申请或资质审核流程。

| 方法和路径 | 调用者 | 功能 |
| --- | --- | --- |
| GET `/internal-releases` | 内测账号 | 每端最近 3 个成功产物及近 30 天失败记录 |
| GET `/internal-releases/artifacts/{id}/download` | 内测账号 | 302 到 10 分钟有效的 Android/HarmonyOS 私有下载地址 |
| GET `/internal-releases/artifacts/{id}/manifest?ticket=...` | 短时页面授权 | iOS OTA XML manifest，IPA 地址同样限时 10 分钟 |
| POST `/internal-releases/ci/releases` | CI | 创建或按 `runId` 幂等恢复统一发布 |
| POST `/internal-releases/ci/artifacts/{id}/upload` | CI | 按文件大小签发 60 分钟有效的预签名 PUT |
| POST `/internal-releases/ci/artifacts/{id}/complete` | CI | 核验对象大小并记录 SHA-256，开放下载 |
| POST `/internal-releases/ci/artifacts/{id}/fail` | CI | 标记单端失败，不影响其他平台 |
| POST `/internal-releases/ci/delete` | CI | 按发布和可选平台删除记录及对象 |

CI 接口使用 `Authorization: Bearer <BETA_CI_TOKEN>`。创建字段为 `runId,version,buildNumber,commit,platforms`；上传字段为 `size,sha256`，响应另含本次 `uploadId` 和 S3 `checksumSHA256`；完成字段为 `uploadId,size,sha256`；删除字段为 `releaseId` 和可选 `platform`。只接受 `.apk`、`.ipa`、`.hap`，单包最大 500 MiB。每次上传使用独立的临时对象键和按上传尝试分代的最终对象键，S3 校验实际内容 SHA-256，服务端再按源 ETag 条件复制为从未签发 PUT 的最终对象，旧任务或 PUT 重放都不能改写当前产物。完成通知按相同上传尝试、大小和 SHA-256 幂等。

每端第 4 个成功产物开放后清理最旧成功产物。超时上传标记失败，失败记录及残留对象在后续发布维护中于 30 天后清理。删除记录会立即撤销页面和地址签发资格，最终下载对象随删除清理；上传临时对象最迟等对应 PUT 地址到期后，在后续列表或发布维护时清除，避免重放留下孤儿对象。删除当前最新产物后页面自动回退到前一个成功产物。已签发地址在 10 分钟内可由持有者访问，这是对象存储直传的授权边界，不提供长期公开链接。

Android 页面提供 APK 下载，iOS 使用 `itms-services` 和动态 manifest，HarmonyOS 提供 HAP 下载及 `hdc install` 指引。iOS 与 HarmonyOS 设备 UDID 均由维护者在签名 Profile 中预先登记。

## 验证

```sh
python3 -m unittest discover -s tests -p 'test_*.py' -v
```

协作测试启动临时 HTTP 服务和独立 SQLite 文件，覆盖编辑锁、提交回执、邀请状态、满员并发、归档隔离、头像权限与 ETag/304、错误码映射和数据库升级、回滚、再升级、分批孤儿行清理与历史邀请回填。`test_invite_preview.py` 覆盖按码预览的响应形状、只读性（预览前后全库逐行一致）、无效 / 过期 / 已使用 / 孤儿码、未登录与请求体校验，以及永久归类、删除清理、启动归类回填（含已有行不覆盖与分批）和 `todo_scopes` 孤儿行清理。`test_check_records.py` 覆盖操作记录的写入条件、快照字段、历史端点、权限、删除与旧式删除语句。`test_beta_release.py` 另覆盖内测名单、浏览器 Cookie、CI 鉴权、直传状态、完成幂等、私有下载、iOS manifest、保留数量和按平台删除；对象存储使用测试替身，不需要真实凭据。
