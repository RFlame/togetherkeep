# TogetherKeep v1.0 共享后端接口契约（草案 v1）

状态：草案，供 Android / iOS / HarmonyOS 三端对接；变更会同步三端。
适用服务：`service/server.py`；实现分支目标 main。
基线：main `1c049475a6c6dc15081465193db10d27ee570102`（派工写的是 `8946a09`；其后 #13/#15/#16/#17 只改 CI、契约与文档，`service/`、`tests/` 业务代码未变。实现从当前 main 起分支，PR 说明会写清差异）。本轮跟进修复基线：main `3334f162459d1198faef5a93a2bd73babfa50caf`（PR #23 合并后）。
本轮增量：新增按码预览 `POST /invites/preview` 与清单永久归类字段 `scopeKind`（见 1、2.1、3、4.8、6）；其余字段、端点与错误码不变。
PRD：v1.0 第 4、7 节 + 需求登记 v1.1（邀请入口提示条、拒绝后可再邀、归档复用列表接口）。

## 0. 兼容原则

- 只增字段与端点，不改既有字段名、JSON 类型、排序和含义。旧客户端忽略未知字段即可。
- 新客户端必须容忍旧服务缺字段：`creator`、`members[].avatarUrl`、`members[].joinedAt`、`invites`、`archivedByMe`、`archivedAt` 缺失时按「未知/无」处理。
- 旧端点（注册/登录/state/me/profile/todos/invite/join/remove-member/lock/renew/unlock/items/edit/edit-title/delete/delete-item/check/logout）请求与成功响应形状不变。
- 删除仍仅 Todo 创建者；标题与正文编辑的租约逻辑不变。

## 1. Todo 快照（`GET /state` 的 `todos[]`）

```json
{
  "id": "…", "title": "周末采购", "titleVersion": 1, "ownerId": "…",
  "scopeKind": "standalone",
  "creator": {"id": "…", "name": "林夏", "avatarUrl": "/users/…/avatar"},
  "createdAt": 1765296000000,
  "members": [
    {"id": "…", "name": "林夏", "avatarUrl": "/users/…/avatar", "joinedAt": 1765296000000},
    {"id": "…", "name": "周宁", "avatarUrl": null, "joinedAt": 1765300000000}
  ],
  "invites": [
    {"id": "…", "invitee": {"id": "…", "name": "陈默", "avatarUrl": null},
     "inviterId": "…", "status": "pending",
     "createdAt": 1765300000000, "expiresAt": 1765386400000, "respondedAt": null}
  ],
  "archivedByMe": false,
  "archivedAt": null,
  "items": [ … ], "lock": null
}
```

字段规则：

- `creator`：新增，`{id, name, avatarUrl}`；`avatarUrl` 为 `null` 或相对路径 `/users/<userId>/avatar`。保留 `ownerId` 不变。
- `scopeKind`：新增，字符串 `"personal"` 或 `"standalone"`，每张 Todo 必带。`standalone` 表示这张清单已永久归为单独共享：首次成功发出定向邀请（`POST /todos` 带非空 `invitees`、`POST /todos/{id}/invites`）或成功生成邀请码（`POST /todos/{id}/invite`）时设置，之后永不回退——撤回、拒绝、过期、移除成员、成员退出都不会让它变回 `personal`；只有整张清单删除才清除。发送失败、仅打开邀请页、`invitees` 为空都不改变分类。存量清单按历史证据回填（见第 6 节）。客户端 shared 判定：`scopeKind` 存在时 `shared = (scopeKind == "standalone")`；连旧服务（缺该字段）时退回 `members.size > 1`。成员页说明与首页分组（个人 / 协作）都用这个 shared。
- `members`：仍包含创建者，顺序仍为加入顺序（创建者最前）。每项新增：
  - `avatarUrl`：`null` 或 `/users/<userId>/avatar`；
  - `joinedAt`：加入时间，Unix 毫秒整数；旧数据（升级前已加入）为 `null`。
- `invites`：新增。该 Todo 的定向邀请，`createdAt` 降序；`status` 为 `pending` / `declined` / `expired`（查询时按 `expiresAt` 计算，不物理删除）。`accepted` 不应出现在这里（接受后成为成员）。待确认名单 = `status == "pending"`；成员页「已拒绝」= `status == "declined"`。`invitee` 含 `id,name,avatarUrl`；`respondedAt` 为拒绝时间或 `null`。
- `archivedByMe`：新增，始终返回布尔值，按当前登录用户计算。
- `archivedAt`：新增，当前用户归档时间（Unix 毫秒）或 `null`。
- 已归档（`archivedByMe=true`）的 Todo 与其他 Todo 使用完全相同的快照，`invites` 照常返回；`archivedByMe` 只影响客户端分 tab，不裁剪成员/邀请信息。
- 列表与详情使用同一快照结构（本期不新增独立视图接口；归档靠 `archivedByMe` 客户端分 tab）。

## 2. 新增端点

| 方法 | 路径 | 请求 | 成功响应 | 说明 |
| --- | --- | --- | --- | --- |
| GET | `/collaborators/recent` | 无 | `{"collaborators":[{"id","name","avatarUrl","lastCollaboratedAt"}]}` | 最近协作过的人，≤20，`lastCollaboratedAt` 降序 |
| GET | `/invites` | 无 | `{"invites":[{"id","todo":{"id","title"},"inviter":{"id","name","avatarUrl"},"createdAt","expiresAt"}]}` | 我收到的待确认且未过期的邀请，`createdAt` 降序 |
| POST | `/todos` | 既有 `title`、`requestId?`；新增可选 `invitees: [userId,…]` | `{"id":"…","invites":[同快照 invite…]}` | 原子创建 Todo + 定向邀请；不传 `invitees` 时响应与旧版一致（只多一个空 `invites` 也可） |
| POST | `/todos/{id}/invites` | `{"userId":"…"}` 或 `{"username":"…"}` | `{"invite":{同快照 invite…}}` | 仅创建者；二选一。用户名按登录账号精确匹配，不按可变昵称查找；与 ID 方式复用同一邀请，24h 有效 |
| POST | `/todos/{id}/invites/{inviteId}/withdraw` | `{}` | `{}` | 撤回；创建者或已接受成员；pending 含已过期 |
| POST | `/invites/{inviteId}/accept` | `{}` | `{"id":"<todoId>"}` | 仅被邀请人；原子校验 50 人上限 |
| POST | `/invites/{inviteId}/decline` | `{}` | `{}` | 仅被邀请人；保留 `declined` |
| POST | `/todos/{id}/archive` | `{}` | `{"archivedByMe":true}` | 仅当前成员；幂等 |
| POST | `/todos/{id}/unarchive` | `{}` | `{"archivedByMe":false}` | 幂等 |
| GET | `/users/{userId}/avatar` | 无 | 图片二进制（`image/jpeg` 或 `image/png`） | 见第 5 节；无头像 404 |
| POST | `/invites/preview` | `{"code":"…"}`（只含这一个字段） | `{"kind":"directCode","todo":{"id","title"},"inviter":{"id","name","avatarUrl":null},"expiresAt","scope":"single","alreadyMember"}` | 按码预览；需登录；严格只读，见 2.1 |

`GET /users/{userId}/profile`（既有）保持返回内联 `avatar` data URL，不改变。

### 2.1 按码预览（`POST /invites/preview`）

持码人先核对共享范围，再决定是否加入。接口严格只读：不消耗邀请码、不加成员、不改到期时间、不写任何表；预览后放弃，码仍然可用。

- 登录：与其他接口相同，需 `Authorization: Bearer <token>`；未登录返回 401 `{"error":"请重新登录","code":"unauthorized"}`。
- 请求体：必须是 JSON 对象且只含一个字符串字段 `code`；去首尾空白后非空，长度不超过 128。缺字段、多字段、类型不对（含非对象正文）都返回 400 `{"error":"…","code":"bad_request"}`。
- 规范化：去首尾空白后转大写，与 `POST /join` 相同。
- 成功返回 200：

```json
{
  "kind": "directCode",
  "todo": {"id": "…", "title": "周末采购"},
  "inviter": {"id": "…", "name": "林夏", "avatarUrl": null},
  "expiresAt": 1765386400000,
  "scope": "single",
  "alreadyMember": false
}
```

- `todo` 是被邀请的清单，`id` / `title` 的类型与快照一致。
- `inviter` 是清单创建者，`name` 为显示名；`avatarUrl` 固定为 `null`（持码人此时不是成员，头像接口会 404）。
- `expiresAt` 是邀请码到期时间，Unix 毫秒整数。
- `scope` 固定为 `"single"`：只共享这一张清单。
- `alreadyMember` 为当前登录账号是否已是该清单成员（布尔值）。
- 码不存在、已过期、已使用（成功加入后码被删除）或对应清单不存在：404 `{"error":"邀请码无效或已过期","code":"invite_invalid"}`。
- 接受仍是既有的 `POST /join` `{"code": …}`，成功返回 `{"id": …}`；拒绝邀请不调用任何接口，码不会被消耗。

三端加入流程一致：加入协作页右上角「查看邀请」→ 预览页「确认邀请」（标题「单张清单邀请」、清单标题、「邀请人 {name}」、「{到期时间} 前有效」、说明「只共享这张清单的已有及后续内容，不会建立关系。」、危险色文字按钮「拒绝邀请」、底部主按钮「仅加入这张清单」）→ `POST /join`。

## 3. 错误码

新增端点错误体统一为 `{"error":"中文提示","code":"机器码"}`；`code` 供客户端判断，`error` 供直接展示。旧端点错误体保持只有 `error`。

| HTTP | code | 触发 |
| --- | --- | --- |
| 400 | `bad_request` | 参数缺失/类型错误、`invitees` 非数组或超过 50 项 |
| 400 | `invalid_invitee` | 邀请校验失败：创建时 `invitees` 含不存在用户或自己；发送邀请时被邀请人不存在。响应附 `invalidUserIds`。注意：单发邀请给「自己」时自己已是成员，返回 409 `already_member`，不用本码 |
| 401 | `unauthorized` | 未登录/会话失效（沿用「请重新登录」） |
| 403 | `forbidden` | 非成员访问、非创建者发送邀请 |
| 404 | `invite_not_found` | 邀请不存在、已撤回或已被处理 |
| 404 | `invite_invalid` | `POST /invites/preview` 的码不存在、已过期、已使用或对应清单不存在：`{"error":"邀请码无效或已过期","code":"invite_invalid"}` |
| 404 | `avatar_not_found` | 该用户无头像（或无权查看） |
| 404 | `not_found` | 新端点请求的路径或资源不存在，且无更具体的码 |
| 409 | `members_full` | 发送定向邀请时成员已满，或 `POST /invites/{inviteId}/accept` 时成员已满 50 人：`{"error":"成员已满（最多 50 人）","code":"members_full"}`。旧端点 `POST /join` 满员只返回 `{"error":"成员已满（最多 50 人）"}`，**不带 `code`** |
| 409 | `invite_expired` | 邀请已过期 |
| 409 | `already_member` | 对方已是成员，再次邀请 |
| 409 | `request_conflict` | 数据库 `UNIQUE`/`PRIMARY KEY` 约束冲突（并发或旧库遗留数据的兜底，可重试），`{"error":"数据冲突，请重试","code":"request_conflict"}` |
| 413 | `request_too_large` | 协作端点请求正文超过 256000 字节（按路径判定，不解析正文） |
| 413 | （沿用） | 头像超过 256 KiB（既有资料接口），仍只有 `error` |
| 423 | `locked` | 新端点因编辑锁拒绝，且无更具体的码 |
| 503 | `service_unavailable` | 数据库 `FOREIGN KEY`/`NOT NULL`/`CHECK` 约束失败、其他 `IntegrityError`，或 SQLite 暂时无法完成操作：`{"error":"数据服务暂不可用，请重试","code":"service_unavailable"}`。服务端视为数据/服务问题并记录 stderr，客户端可提示稍后重试 |

旧端点错误体保持只有 `error`。`POST /todos` 在正文可解析时仅当显式传入 `invitees` 才返回 `code`；正文超过上限时无法解析，按路径补 `code:"request_too_large"`（即使旧客户端未传 `invitees` 也只新增字段，不删 `error`）。`PATCH /me` 等旧端点的 413 仍只有 `error`。服务端按异常信息区分 `sqlite3.IntegrityError`：`UNIQUE constraint failed` / `PRIMARY KEY` 冲突 → 409 `{"error":"数据冲突，请重试"}`（协作端点附 `code:"request_conflict"`，可重试）；`FOREIGN KEY constraint failed` / `NOT NULL constraint failed` / `CHECK constraint failed` 及其他 `IntegrityError` → 503 `{"error":"数据服务暂不可用，请重试"}`（协作端点附 `code:"service_unavailable"`），并在 stderr 记录异常，视为服务端数据问题；`sqlite3.OperationalError` 同样返回 503。不向客户端暴露 500。

幂等：重复 `accept`（已接受）返回 200 `{"id":todoId}`；重复 `decline` 返回 200；重复 `archive/unarchive` 返回 200。

## 4. 业务规则

1. **50 人上限**：创建者 + 已接受成员；待确认不占名额。`accept` 在 `BEGIN IMMEDIATE` 事务内 `COUNT(members) >= 50` 即返回 `members_full`，不改变邀请（仍为 pending）；有名额后同一邀请可再次接受。**发送邀请时若当前成员已满 50 也返回 409 `members_full`（服务端兜底）**，不影响已存在的 pending 邀请。链接码 `/join` 同样校验上限（新增行为，旧客户端仅表现为 409 + 中文 `error`）；`/join` 是旧端点，满员错误体只有 `error`，不带 `code`。
2. **24h 过期**：`expiresAt = createdAt + 86400000`（毫秒）。查询时把过期 pending 呈现为 `expired`；不删除、不通知、不影响他人列表；被邀请人 `/invites` 不返回过期项。过期 pending 仍可按 4.4 撤回（见 4.4）。
3. **发送/重复邀请**：仅 Todo 创建者可发；被邀请人必须是已有账号且不是成员；同一 Todo 可重复邀请（刷新 `createdAt/expiresAt`，同一 inviteId）。拒绝或过期后可立即重新邀请，无冷却；重新邀请把该行重置为 `pending`。被移除成员也可重新邀请。创建时 `invitees` 含不存在用户或自己 → 400 `invalid_invitee` 并返回 `invalidUserIds`，整单不创建（创建时自己还不是成员）；重复 ID 去重不报错；数组长度上限 50（超出 400 `bad_request`）。单发 `POST /todos/{id}/invites` 给自己（已是成员）→ 409 `already_member`，给不存在用户 → 400 `invalid_invitee`。当前成员已满 50 时 `POST /todos/{id}/invites` 返回 409 `members_full`（既有 pending 邀请不受影响）。`POST /todos` 带 `invitees` 的 `members_full` 仅为防御性分支：新建 Todo 成员数只有创建者 1 人，正常不可达；若异常触发则整单不创建（同一事务回滚，不留半张 Todo）。
4. **撤回**：创建者或任一已接受成员可撤回 `status='pending'` 的邀请，**不看是否过期**：过期 pending 同样删除该行并返回 200，双方列表随即消失。已 `declined`/`accepted` 或不存在 → 404 `invite_not_found`。`/state` 中过期 pending 在撤回前仍显示 `status:"expired"`，供创建者成员页展示。
5. **接受/入会**：仅被邀请人可 `accept`；成为成员后邀请行置 `accepted`（供重试幂等；快照不返回），Todo 出现在其 `/state`。**任何成功入会路径都会把该 `(todo, invitee)` 定向邀请解析为 `accepted`（`respondedAt:null`），不检查原状态与是否过期**：即使定向邀请已 expired 或 declined，被邀请人先用链接码 `/join` 入会也视为已入会，创建者快照与 `/invites` 都不再显示该邀请，再次定向邀请返回 409 `already_member`。**接受前被邀请人只能看到 `/invites` 中的标题与邀请人，看不到事项内容。**
6. **归档**：每人一个独立状态，只影响本人 `archivedByMe`；可勾选/编辑/删除权限不变；成员被移除或 Todo 删除时清理其归档行。
7. **最近协作**：与我有共同 Todo 的已接受成员（去重、排除自己），按「共同 Todo 中最近一张的 `created_at`」降序（并列按名字），最多 20 人；`lastCollaboratedAt` 为对应毫秒时间，旧数据可能为 `null`。
8. **永久归类**：清单在首次成功发出定向邀请（创建时带非空 `invitees`，或 `POST /todos/{id}/invites` 成功）或成功生成邀请码（`POST /todos/{id}/invite`）的同一事务内写入 `todo_scopes(kind='standalone', shared_at=now, migrated=0)`，快照 `scopeKind` 随之变为 `standalone`。没有任何路径把 `kind` 改回 `personal` 或删除该行；唯一例外是整张清单删除（`POST /todos/{id}/delete`）。撤回邀请、被邀请人拒绝、邀请或码过期、移除成员、成员退出都只动各自的表，不回退分类。发送失败（`invalid_invitee`、`already_member`、`members_full`、`forbidden` 等）或 `invitees` 为空时不写。

## 5. 头像 URL

- 快照只返回相对路径 `/users/<userId>/avatar`，**不**内联 data URL（`/state` 每 2 秒轮询，内联头像会放大响应）。
- `GET /users/{userId}/avatar` 需 `Authorization: Bearer <token>`；返回存储的 JPEG/PNG 原始字节；`Cache-Control: private, max-age=300`，附 `ETag`。请求带 `If-None-Match` 时按 HTTP 弱比较解析：头值可为逗号分隔的多个 ETag、每项可带 `W/` 弱前缀，或为 `*`；任一项与当前 `ETag` 弱比较匹配即返回 **304**，无 body，仍带 `ETag` 与 `Cache-Control: private, max-age=300`；不匹配返回 200 和图片。
- 可见性：本人；或与目标共享至少一张 Todo；或与目标之间存在未过期的 pending 定向邀请。否则 404 `avatar_not_found`。
- 无头像时 `avatarUrl` 为 `null`，客户端用名字**首字**占位（PRD 正文「末字」为笔误，验收条件、UI 稿与产品确认均为首字，三端按首字实现）。
- 若某端无法带 header 取图，请反馈，可退回按 `/users/{id}/profile` 取 data URL（该接口不变）。

## 6. 数据迁移（存量 SQLite）

只新增表，不给既有表加列（关键：回滚到旧服务时其 `INSERT INTO members VALUES(?,?)` 仍可用）：

```sql
CREATE TABLE IF NOT EXISTS member_joined(
 todo TEXT NOT NULL, user_id TEXT NOT NULL, joined_at INTEGER NOT NULL, PRIMARY KEY(todo,user_id));
CREATE TABLE IF NOT EXISTS todo_archives(
 todo TEXT NOT NULL, user_id TEXT NOT NULL, archived_at INTEGER NOT NULL, PRIMARY KEY(todo,user_id));
CREATE TABLE IF NOT EXISTS targeted_invites(
 id TEXT PRIMARY KEY, todo TEXT NOT NULL, inviter TEXT NOT NULL, invitee TEXT NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending', created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL,
 responded_at INTEGER, UNIQUE(todo,invitee));
CREATE INDEX IF NOT EXISTS invites_by_invitee ON targeted_invites(invitee,status);
CREATE INDEX IF NOT EXISTS invites_by_todo ON targeted_invites(todo);
CREATE INDEX IF NOT EXISTS archives_by_user ON todo_archives(user_id);
CREATE INDEX IF NOT EXISTS member_joined_by_user ON member_joined(user_id);
CREATE TABLE IF NOT EXISTS todo_scopes(
 todo TEXT PRIMARY KEY, kind TEXT NOT NULL DEFAULT 'standalone' CHECK(kind IN ('personal','standalone')),
 shared_at INTEGER, migrated INTEGER NOT NULL DEFAULT 0);
```

- 升级：启动时 `CREATE TABLE IF NOT EXISTS`，幂等；旧成员无 `member_joined` 行 → `joinedAt:null`。
- 启动清理：每次启动幂等删除四张新表（`targeted_invites`、`todo_archives`、`member_joined`、`todo_scopes`）中 `todo NOT IN (SELECT id FROM todos)` 的孤儿行。清理**按每批 500 行、独立事务循环执行**，直到没有可删行，避免大库/多实例启动时长时间持有写锁；每个表实际清理的行数记录到 stderr。旧服务删除 Todo 会留下孤儿行；新服务启动时物理清理，因此重新升级后既不可见也不残留。
- 启动回填：每次启动幂等修复历史邀请行：凡 `targeted_invites.invitee` 已是该 `todo` 成员的，把 `status` 置为 `accepted`、`responded_at=NULL`，**不论原 `pending`/`declined`/已过期**（过期在存储中仍是 pending）。同样按每批 500 行、独立事务循环执行，并把修复数量记录到 stderr。该迁移用于修复 PR #21 时期「已成为成员但定向邀请未解析」的历史行；修复后快照与 `/invites` 不再显示该邀请，再次定向邀请返回 409 `already_member`。
- 启动归类回填：在上述两项之后单独执行一条 `INSERT OR IGNORE INTO todo_scopes(todo,kind,shared_at,migrated) SELECT … 'standalone',NULL,1 … LIMIT 500`，按 PRD 11.2 的证据把历史共享清单归为单独共享。证据任一成立即算：存在创建者以外的成员；存在 `targeted_invites` 记录（不论 pending / declined / accepted / 已过期）；存在 `invitations` 记录（不论未使用或已过期）；存在非创建者创建的事项；存在非创建者的操作记录。只有创建者、无上述证据的清单不写行，快照 `scopeKind` 为 `personal`。**已有行不覆盖**（`INSERT OR IGNORE`，且每批只选取尚无 `todo_scopes` 行的清单）；回填行 `shared_at` 为 `NULL`（历史共享时间未知）、`migrated=1`，运行期写入的行为 `migrated=0`。同样按每批 500 行、独立事务循环执行，数量记录到 stderr。
- 回滚：旧服务在升级后的库上可正常注册/创建/加入/读写；新表被忽略。`todo_scopes` 行不会被旧服务改写或删除，回滚期间发出的邀请或码留下的证据在再次升级时由归类回填补上。
- 再升级：再次启动新服务，缺 `member_joined` 的旧成员仍为 `null`，不报错。
- 旧数据边界：`todos.owner` 一直非空，创建者信息可读；旧成员 `joinedAt:null`；旧事项 `creatorId` 为空时沿用既有行为（单条删除被拒）；历史归档/邀请为空。

## 7. 三端对接待确认项

1. 创建时邀请若 `invitees` 含无效 userId：整单 400、不创建（原子），并返回 `code:"invalid_invitee"` 与 `invalidUserIds` 列表，供客户端提示「部分协作人不可用」并让用户移除后重试。iOS、Android、HarmonyOS 均已确认。
2. 头像图片需带 Bearer header 加载并本地缓存；三端均已确认（各自 HTTP 客户端自定义加载器 + 本地缓存，遵守 ETag/300s，404 走首字占位）。
3. `GET /invites` 本期不做未读标记/推送；三端均已确认。
4. 归档 Todo 的快照同样返回 `invites`（成员页/详情需要看到待确认与已拒绝）。
5. 成员已满 50 时发送邀请返回 409 `members_full`（Android 要求服务端兜底）；既有 pending 不受影响，接受时仍原子校验。iOS / HarmonyOS 已收到增量。
6. `members[]` 顺序即加入顺序（创建者最前）；旧数据 `joinedAt:null` 时客户端按数组顺序显示头像，不自行按 null 排序。已与全部三端确认。
7. `POST /todos` 带 `invitees` 的 `members_full` 是防御性分支（新建时成员仅创建者，正常不可达）；异常触发时整单不创建、不留半张 Todo。`/todos/{id}/invites` 的满员校验可达且必须测。
8. 无头像占位统一按名字**首字**（PRD 正文「末字」笔误），三端一致。
9. 按码预览的 `inviter.avatarUrl` 固定为 `null`（持码人此时不是成员，头像接口会 404），预览页不展示成员、事项或操作记录；预览失败统一显示服务端 `error`（404 即「邀请码无效或已过期」）。三端加入流程统一为「查看邀请 → 仅加入这张清单」，拒绝邀请不发请求、不消耗码。
10. `scopeKind` 缺失（连旧服务）时客户端退回 `members.size > 1` 判定 shared；存在时以 `scopeKind == "standalone"` 为准，成员页说明与首页分组都用它。
