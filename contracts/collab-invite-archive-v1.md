# TogetherKeep v1.0 共享后端接口契约（草案 v1）

状态：草案，供 Android / iOS / HarmonyOS 三端对接；变更会同步三端。
适用服务：`service/server.py`；实现分支目标 main。
基线：main `1c049475a6c6dc15081465193db10d27ee570102`（派工写的是 `8946a09`；其后 #13/#15/#16/#17 只改 CI、契约与文档，`service/`、`tests/` 业务代码未变。实现从当前 main 起分支，PR 说明会写清差异）。
PRD：v1.0 第 4、7 节 + 需求登记 v1.1（邀请入口提示条、拒绝后可再邀、归档复用列表接口）。
修订（follow-up）：基线 main `0e6f95fdf50da467ea452ac53e630bab87fee982`（含 #21）。本次不新增或删除字段与端点，只补充错误码兜底、启动清理孤儿行、撤回过期 pending、链接码入会解析定向邀请与头像条件请求 304。

## 0. 兼容原则

- 只增字段与端点，不改既有字段名、JSON 类型、排序和含义。旧客户端忽略未知字段即可。
- 新客户端必须容忍旧服务缺字段：`creator`、`members[].avatarUrl`、`members[].joinedAt`、`invites`、`archivedByMe`、`archivedAt` 缺失时按「未知/无」处理。
- 旧端点（注册/登录/state/me/profile/todos/invite/join/remove-member/lock/renew/unlock/items/edit/edit-title/delete/delete-item/check/logout）请求与成功响应形状不变。
- 删除仍仅 Todo 创建者；标题与正文编辑的租约逻辑不变。

## 1. Todo 快照（`GET /state` 的 `todos[]`）

```json
{
  "id": "…", "title": "周末采购", "titleVersion": 1, "ownerId": "…",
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
| POST | `/todos/{id}/invites` | `{"userId":"…"}` | `{"invite":{同快照 invite…}}` | 发送定向邀请，仅创建者；24h 有效 |
| POST | `/todos/{id}/invites/{inviteId}/withdraw` | `{}` | `{}` | 撤回 pending 邀请（含已过期）；创建者或已接受成员 |
| POST | `/invites/{inviteId}/accept` | `{}` | `{"id":"<todoId>"}` | 仅被邀请人；原子校验 50 人上限 |
| POST | `/invites/{inviteId}/decline` | `{}` | `{}` | 仅被邀请人；保留 `declined` |
| POST | `/todos/{id}/archive` | `{}` | `{"archivedByMe":true}` | 仅当前成员；幂等 |
| POST | `/todos/{id}/unarchive` | `{}` | `{"archivedByMe":false}` | 幂等 |
| GET | `/users/{userId}/avatar` | 无 | 图片二进制（`image/jpeg` 或 `image/png`） | 见第 5 节；无头像 404 |

`GET /users/{userId}/profile`（既有）保持返回内联 `avatar` data URL，不改变。

## 3. 错误码

新增端点错误体统一为 `{"error":"中文提示","code":"机器码"}`；`code` 供客户端判断，`error` 供直接展示。旧端点错误体保持只有 `error`；唯一例外是协作端点正文超限的 413 会在解析正文前新增 `code`（原有 `error` 保留，属兼容加法）。

| HTTP | code | 触发 |
| --- | --- | --- |
| 400 | `bad_request` | 参数缺失/类型错误、`invitees` 非数组或超过 50 项 |
| 400 | `invalid_invitee` | 邀请校验失败：创建时 `invitees` 含不存在用户或自己；发送邀请时被邀请人不存在。响应附 `invalidUserIds`。注意：单发邀请给「自己」时自己已是成员，返回 409 `already_member`，不用本码 |
| 401 | `unauthorized` | 未登录/会话失效（沿用「请重新登录」） |
| 403 | `forbidden` | 非成员访问、非创建者发送邀请 |
| 404 | `invite_not_found` | 邀请不存在、已撤回或已被处理 |
| 404 | `avatar_not_found` | 该用户无头像（或无权查看） |
| 404 | `not_found` | 新端点资源不存在的兜底默认码；邀请与头像仍分别使用上面更具体的码 |
| 409 | `members_full` | 发送/创建邀请时成员已满，或接受/链接码加入时已满 50 人：`{"error":"成员已满（最多 50 人）","code":"members_full"}` |
| 409 | `invite_expired` | 邀请已过期 |
| 409 | `already_member` | 对方已是成员，再次邀请 |
| 409 | `request_conflict` | 数据冲突（SQLite 唯一/外键等约束）；新端点默认 409 码 |
| 413 | `request_too_large` | 协作端点（`POST /todos`、`/todos/{id}/invites`、`withdraw`、`archive`、`unarchive`、`/invites/{id}/accept`、`decline`）请求正文超过 256000 字节，解析前拒绝；旧端点错误体仍保留 `error`，仅新增该 `code` |
| 423 | `locked` | 清单正被其他会话编辑；新端点兜底默认码。既有 `lock` 端点错误体仍只有 `error` |

`code` 的默认映射为 400 `bad_request`、401 `unauthorized`、403 `forbidden`、404 `not_found`、409 `request_conflict`、413 `request_too_large`、423 `locked`；邀请/头像等具体场景显式给出更精确的码时以显式码为准。`sqlite3.IntegrityError` 统一映射为 409 `{"error":"数据冲突，请重试","code":"request_conflict"}`（旧端点错误体只有 `error`）。

幂等：重复 `accept`（已接受）返回 200 `{"id":todoId}`；重复 `decline` 返回 200；重复 `archive/unarchive` 返回 200。

## 4. 业务规则

1. **50 人上限**：创建者 + 已接受成员；待确认不占名额。`accept` 在 `BEGIN IMMEDIATE` 事务内 `COUNT(members) >= 50` 即返回 `members_full`，不改变邀请（仍为 pending）；有名额后同一邀请可再次接受。**发送邀请时若当前成员已满 50 也返回 409 `members_full`（服务端兜底）**，不影响已存在的 pending 邀请。链接码 `/join` 同样校验上限（新增行为，旧客户端仅表现为错误提示）。
2. **24h 过期**：`expiresAt = createdAt + 86400000`（毫秒）。查询时把过期 pending 呈现为 `expired`；不删除、不通知、不影响他人列表；被邀请人 `/invites` 不返回过期项。
3. **发送/重复邀请**：仅 Todo 创建者可发；被邀请人必须是已有账号且不是成员；同一 Todo 可重复邀请（刷新 `createdAt/expiresAt`，同一 inviteId）。拒绝或过期后可立即重新邀请，无冷却；重新邀请把该行重置为 `pending`。被移除成员也可重新邀请。创建时 `invitees` 含不存在用户或自己 → 400 `invalid_invitee` 并返回 `invalidUserIds`，整单不创建（创建时自己还不是成员）；重复 ID 去重不报错；数组长度上限 50（超出 400 `bad_request`）。单发 `POST /todos/{id}/invites` 给自己（已是成员）→ 409 `already_member`，给不存在用户 → 400 `invalid_invitee`。当前成员已满 50 时 `POST /todos/{id}/invites` 返回 409 `members_full`（既有 pending 邀请不受影响）。`POST /todos` 带 `invitees` 的 `members_full` 仅为防御性分支：新建 Todo 成员数只有创建者 1 人，正常不可达；若异常触发则整单不创建（同一事务回滚，不留半张 Todo）。
4. **撤回**：创建者或任一已接受成员可撤回 `status='pending'` 的邀请；**不看是否过期**，一律删除该行并返回 200，撤回后双方列表消失。已 declined/accepted 或不存在返回 404 `invite_not_found`。`/state` 里过期 pending 仍显示 `status:"expired"`（供创建者成员页展示），与「可撤回」并不矛盾。
5. **接受**：仅被邀请人；成为成员后邀请行置 `accepted`（供重试幂等；快照不返回），Todo 出现在其 `/state`。**任何入会路径成功后**（`accept` 或链接码 `/join`），都把该 Todo 下该用户的定向邀请行置为 `accepted`，不限原 status 与是否过期；因此过期定向邀请经 `/join` 入会后不再出现在创建者快照和双方列表中，创建者再邀请返回 409 `already_member`。**接受前被邀请人只能看到 `/invites` 中的标题与邀请人，看不到事项内容。**
6. **归档**：每人一个独立状态，只影响本人 `archivedByMe`；可勾选/编辑/删除权限不变；成员被移除或 Todo 删除时清理其归档行。
7. **最近协作**：与我有共同 Todo 的已接受成员（去重、排除自己），按「共同 Todo 中最近一张的 `created_at`」降序（并列按名字），最多 20 人；`lastCollaboratedAt` 为对应毫秒时间，旧数据可能为 `null`。

## 5. 头像 URL

- 快照只返回相对路径 `/users/<userId>/avatar`，**不**内联 data URL（`/state` 每 2 秒轮询，内联头像会放大响应）。
- `GET /users/{userId}/avatar` 需 `Authorization: Bearer <token>`；返回存储的 JPEG/PNG 原始字节；`Cache-Control: private, max-age=300`，附 `ETag`。
- 支持条件请求：请求带 `If-None-Match` 且与当前头像 `ETag` 匹配时返回 304，无正文，仍带 `ETag` 与 `Cache-Control: private, max-age=300`；不匹配按 200 返回完整图片。客户端可继续用缓存。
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
```

- 升级：启动时 `CREATE TABLE IF NOT EXISTS`，幂等；旧成员无 `member_joined` 行 → `joinedAt:null`。
- 启动清理：同一启动迁移事务内幂等物理清理三张新表中 `todo NOT IN (SELECT id FROM todos)` 的孤儿行，正常数据不受影响。
- 回滚：旧服务在升级后的库上可正常注册/创建/加入/读写；新表被忽略。旧服务删除 Todo 只会删 `todos` 等旧表，会留下孤儿行；新服务下次启动时即按上一条清理，不必等到删除某张 Todo 才清理。
- 再升级：再次启动新服务会重复执行启动清理（幂等），缺 `member_joined` 的旧成员仍为 `null`，不报错。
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
