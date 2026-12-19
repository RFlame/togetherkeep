# 关系协作 V2 接口提案

2026-12-17 · 待实现 · [技术方案](../docs/RELATIONSHIP_TECH_PLAN.md) · [任务](../docs/RELATIONSHIP_TASKS.md) · [PRD](../docs/PRD.md#relationship-tests) · [现行接口](../service/README.md#数据和请求)

本文件用于拆分服务与三端开发，示例中的账号、ID 和版本为虚构值。现行 [V1 样例](state/example.json) 保持不变。首个契约任务将各状态补成机器可读样例，并在三端与服务测试中复用。

> **V1 已实现的子集（2026-12-18）**：V1 服务已实现本提案中「按码预览 + 单张清单」这一子集，详见 [v1.0 契约 2.1](collab-invite-archive-v1.md)。`POST /invites/preview` 在 V1 **只接受 `{code}`**（不接受 `{kind, inviteId}`），成功返回第 4 节 `directCode` 的单张预览字段 `kind, todo, inviter, expiresAt, scope, alreadyMember`，不含 `previewRev`、确认凭据和 `action`；**接受仍是既有的 `POST /join`**，不是 `POST /invites/accept`。V1 的永久归类由快照字段 `scopeKind`（`personal` / `standalone`）表达，对应第 2 节 `scope.kind` 的前两种取值；`relationship` 范围、`/v2` 前缀、版本头与 `seq` 均未实现。

## 1. 服务模式与请求边界

新增 `GET /capabilities`。无需登录，不写数据，禁用缓存。返回服务运行模式、批次、支持的客户端协议和更新说明。示例为当前设备通过兼容检查的情况。

```json
{
  "mode": "relationship",
  "epoch": "rollout-1",
  "protocol": 2,
  "supported": true,
  "updateHint": "请从原安装渠道更新相互记后继续使用"
}
```

| 输入或状态 | 行为 |
| --- | --- |
| 新端启动、回到前台、账号或服务地址变化 | 能力请求携带 `X-TK-Platform`（`android / ios / harmony`）、`X-TK-Build`（该平台构建号）、`X-TK-Protocol: 2`。服务按本次请求核对该平台已验证的构建范围。构建号随安装包提供，不能按账号记住通过结果 |
| `legacy` | 使用原接口和原权限，关系功能关闭。新端保存当前批次，遇到旧接口被停用先重新查询。先部署支持能力查询的服务，超时、404 和未知模式均不猜测降级 |
| `maintenance` | 返回等待和重试。除能力查询等允许的入口，禁止 App 操作，不能落空快照或补交请求 |
| `relationship` | 新端每次请求包括头像上传、头像下载、登录和注册均带上述三头与 `X-TK-Epoch`。成功核验才进入 `/v2`。有效旧令牌照用。旧 App 路径、缺头、构建不明、协议不支持均拦截，不消耗邀请或创建会话 |
| 独立入口 | 保留原 `POST /logout`、`GET /health`、`/beta`、`/beta/login`、`/internal-releases` 及其现有子路由，方法、登录、名单、发布密钥等按原规则。不能经内测路由访问 App 资源 |

下文路径统一省略 `/v2`。除登录注册，沿用 `Authorization: Bearer <token>`。版本头只控制兼容性，所有业务授权独立校验。时间为服务端 Unix 毫秒，达到 `expiresAt` 即失效。ID 和版本串不透明，用户输入的关系名按原文往返。非二进制响应为 UTF-8 JSON。业务失败使用稳定 `code`，客户端不解析中文文案分支。

## 2. 快照和读取

| 方法与路径 | 输入及返回 |
| --- | --- |
| `POST /register`、`POST /login`、`POST /logout` | 复用账号、密码与令牌格式。注销只影响本会话和锁 |
| `GET /state` | 在同一读事务返回完整授权快照。包含当前账号、所有范围、归档、关系、可管理的提议与邀请、收件箱摘要和提示。无权对象不返回。空关系单独返回 |
| `GET /todos/{t}/records?itemId={i}` | 复核清单和事项归属。沿用[现有记录响应](check-records-v1.md)，按追加顺序返回，页面倒序。只在内存缓存 |
| `GET /me`、`PATCH /me`、`GET /users/{u}/profile`、`GET /users/{u}/avatar` | 沿用资料字段。头像 URL 带 V2 前缀。按本人、共同有效关系或共同清单授权。历史署名不能据此访问离开者资料。邀请投影只允许展示有关人的必要信息 |
| `GET /collaborators/recent` | 当前共同清单含归档，最新共同清单创建时间降序，最多 20 位，含账号 ID。邀请、仅同处空关系均不计入 |
| `GET /relationships/{r}/ending` | 按当前资格只返回一种动作。已成立返回 `dissolve, name, memberCount, todoCount, endRev`。待建立返回 `cancel, name, todoCount, pendingCount, titles, cancelRev`。计数含归档，只给有权结束者 |
| `POST /invites/preview` | 入参为 `{kind, inviteId}` 或 `{code}` 二选一。只读，码放请求体，返回第 4 节的脱敏确认信息，不能加入或消耗码 |

快照示例中，林夏曾离开后重入，仍是「采购」的创建者。她能编辑、归档，不能删事项或整张。另一张「露营」仅本人可见，仍为单独共享。两张均无事项。

```json
{
  "epoch": "rollout-1",
  "seq": 72,
  "serverTime": 1797500000000,
  "user": {"id": "u1", "name": "林夏"},
  "relationships": [
    {
      "id": "r1", "name": "家人", "state": "active", "paused": false,
      "createdAt": 1797100000000, "displayHint": null,
      "managerId": "u2", "accessId": "m7", "returning": true,
      "nameRev": "n3", "audienceRev": "a5", "memberRev": "b4",
      "members": [
        {"id": "u1", "name": "林夏", "avatarUrl": null, "memberKey": "k7"},
        {"id": "u2", "name": "周宁", "avatarUrl": null, "memberKey": "k2"}
      ],
      "permissions": ["createTodo", "rename", "propose", "leave"],
      "proposals": [], "invites": []
    }
  ],
  "todos": [
    {
      "id": "t1", "title": "采购", "titleVersion": 2, "ownerId": "u1",
      "creator": {"id": "u1", "name": "林夏", "avatarUrl": null},
      "createdAt": 1797200000000, "scope": {"kind": "relationship", "relationId": "r1"},
      "accessId": "m7", "permissions": ["addItem", "edit", "check", "archive", "openRelation"],
      "archivedByMe": false, "archivedAt": null, "fresh": false,
      "items": [], "lock": null
    },
    {
      "id": "t2", "title": "露营", "titleVersion": 1, "ownerId": "u1",
      "creator": {"id": "u1", "name": "林夏", "avatarUrl": null},
      "createdAt": null, "scope": {"kind": "standalone"},
      "accessId": "d2", "permissions": ["addItem", "edit", "check", "archive", "deleteItem", "deleteTodo", "manageDirect"],
      "members": [{"id": "u1", "name": "林夏", "avatarUrl": null, "memberKey": "dk2"}],
      "invites": [], "codes": [], "pendingCount": 0,
      "archivedByMe": true, "archivedAt": 1797400000000, "fresh": false,
      "items": [], "lock": null
    }
  ],
  "incoming": [], "notices": []
}
```

- `seq` 是已提交数据序号，按批次比较。写操作成功返回 `epoch, seq`，新建时附对象 ID。收到写结果后丢弃更早的快照。无写入也可能有邀请或租约过期，同序号以最新有效请求为准。服务不缓存跨账号响应。
- `scope.kind` 只接受 `personal / standalone / relationship`。关系用 `relationId` 关联唯一名单，其余两种返回各自名单。关系态 `pending / active`，`paused` 独立。仅余一人的已成立关系仍为 `active`。同名辅助信息 `displayHint` 非空时提供最近保留的清单标题和必要的短编号，与创建时间同显。不得在邀请预览中使用。
- `accessId` 只发本人的本次资格。成员列表的 `memberKey` 标记目标账号本次加入，由服务器按资格派生，不能代替登录或授权。关系权限枚举另含 `invite, approve, remove, cancel, dissolve`，单张协作者另有 `leaveDirect`。邀请行分别提供 `canWithdraw, canResend, canViewCode`。能力缺失时禁止对应动作。未知归属、缺资格、缺整段名单或快照不完整时拒绝替换本机已验证数据并停止提交。
- `items`、`lock`、`lastRecord`、`recordCount` 沿用 V1 类型。清单归属、归档和锁独立。清单 `permissions` 表达身份权限，视图另叠加实时锁。详情提示使用当前关系的 `returning` 和 `managerId`。
- `incoming` 只列本人待接受的定向邀请摘要，含 `kind, inviteId, expiresAt` 及允许的预览字段。审批中只给提议人和当前管理员。管理行含 ID、目标、状态、到期时间、可用动作，不含明码。直接共享普通成员仅得待接受数量。提示按账号返回 `id, kind, subjectId?, payload`，包含加入、退出、被移除、接任、提议结果、过渡说明、旧单权限及失效码提醒。受限内容只能通过最新有效对象解引用。

## 3. 命令

以下均为 POST。除只读预览、取码、锁、勾选、已读和结果核对，业务命令必带唯一 `requestId`。操作已有清单或关系时带调用者的 `accessId`，受邀人的操作改用受邀账号与预览凭据。路径中的 `r/t/i/p` 分别代表关系、清单、邀请或码、提议 ID，按资源区分。表内花括号中的多个动作表示并列路由。

| 资源与动作 | 参数和结果 |
| --- | --- |
| `/relationships` | `name, targets[]`，每个目标传 `userId` 或 `username` 之一。至少一名有效受邀人。按全部目标判重，待建立关系、发起人资格、第一批定向邀请原子创建 |
| `/relationships/{r}/rename` | `name, nameRev`，复核当前成员及原文。待建立时按指定集合和已触发暂停的组合重新检查，通过后清除暂停 |
| `/relationships/{r}/proposals`、`/relationships/{r}/proposals/{p}/{approve,reject,withdraw}` | 提议含一个 `target`。批准需当前管理员显式操作，检查提议未处理、未到期、提议人仍具原资格。同目标已有有效邀请时返回当前状态，不生成第二份 |
| `/relationships/{r}/invites`、`/relationships/{r}/invites/{i}/{resend,withdraw,code}` | 管理员传 `targets[]`。待建立按现有有效受邀人并上新增目标再检查。首份接受再次检查实际两人。重发沿用原期限和码。查看码只返回对应一份，撤回同时停用码 |
| `/relationships/{r}/remove` | 管理员提交 `userId, memberKey, memberRev`，禁止移除自己。目标已离开重入须重新确认 |
| `/relationships/{r}/leave` | `memberRev`。管理员退出附 `successorId, successorKey`，唯一接任者也核对。本人原确认不得用于刚接任后的管理员退出。末人拒绝 |
| `/relationships/{r}/dissolve`、`/relationships/{r}/cancel` | 各自提交 `endRev` 或 `cancelRev`。版本源见[确认表](../docs/RELATIONSHIP_TECH_PLAN.md#transactions)。待建立已变为成立时返回 `already_established`，不得调用解散 |
| `/todos` | `title, scope`。个人仅 `kind`。单独共享另传非空 `invitees[]`，整单校验并原子发出。关系另传 `relationId, accessId, audienceRev`，如下面示例。拒绝不匹配的字段组合和自动降级 |
| `/todos/{t}/invites`、`/todos/{t}/invites/{i}/withdraw` | 仅关系外的创建者发给一个指定账号或撤回。有效时重发单张刷新期限。首次成功变更归属 |
| `/todos/{t}/codes`、`/todos/{t}/codes/{i}/{show,revoke}` | 单张创建者生成、查看或作废码。返回码 ID、码及期限。生成即单独共享。重试同一次生成只确认原码 ID，明码经授权后再取 |
| `/todos/{t}/remove-member`、`/todos/{t}/leave` | 创建者传 `userId, memberKey`，移除并废全部未用码。协作者自行退出不废码。均清该成员归档和锁，保留其他定向邀请 |
| `/todos/{t}/{lock,renew,unlock}` | 获取返回 `lease, todo`，续期与释放传 `lease`。锁绑定清单、资格和登录会话。锁状态只影响共享写入 |
| `/todos/{t}/{items,edit,edit-title}` | 新增传 `text`，编辑传 `itemId, text, version, lease`，改标题传 `title, version, lease`。保持原创建者和勾选状态 |
| `/todos/{t}/check` | `itemId, done`，目标布尔值，无操作 ID。结果不明先刷新，不自动重新覆盖另一人的后续勾选 |
| `/todos/{t}/{delete-item,delete}` | 单条另传 `itemId`。二次确认后复核目标、资格、角色与其他会话持锁，无正文或清单版本参数 |
| `/todos/{t}/{archive,unarchive,seen}`、`/notices/{id}/seen` | 归档只影响本人。详情已读和提示确认天然幂等，提示仅本人可确认。首页勾选不标详情已读 |

新建请求中，`scope` 必填。个人只传 `{"kind":"personal"}`。单独共享传 `{"kind":"standalone","invitees":["u2","u3"]}`，只接受账号 ID。关系传下例的四个范围字段。保存前改选范围或冲突后重新确认须换新操作 ID。没有移动、复制、修改归属或单独移交管理员的接口。

```json
{
  "requestId": "op-create-1",
  "title": "下周食谱",
  "scope": {"kind": "relationship", "relationId": "r1", "accessId": "m7", "audienceRev": "a5"}
}
```

## 4. 预览与确认

扫码和手输统一解析 `togetherkeep://invite/<code>` 或 16 位大写十六进制。三端只回填，服务端根据码摘要定位唯一类型。单张和关系均有效 24 小时，只允许一位新成员成功一次。关系码额外绑定指定账号。

```json
{
  "kind": "relationship",
  "inviteId": "ri8",
  "previewRev": "v8",
  "name": "店里",
  "state": "active",
  "memberCount": 4,
  "manager": {"name": "阿川"},
  "proposer": {"name": "陈一"},
  "approver": {"name": "小雨"},
  "expiresAt": 1797507200000,
  "scope": "allRetainedAndFuture",
  "returning": true,
  "paused": false,
  "separateRequired": false,
  "action": "join"
}
```

| 类型 | 可见字段与提交方式 |
| --- | --- |
| 关系 `relationship` | 待建立给 `founder`，成立给 `manager`。仅有提议时给 `proposer, approver`。不得返回其他名单、清单标题、辅助标题、数量以外的成员明细、事项和记录。重入显示删除限制。互邀已成立且仍可访问时可附 `existingRelationId` |
| 单张定向 `direct` | 仅给标题、邀请人、单张范围及邀请元数据。受邀人可拒绝，不得提前取事项 |
| 单张通用码 `directCode` | 给同样的单张预览和短期确认凭据，凭据绑定账号、码标识、期限与预览。不能仅凭顺序 ID 加入。关闭预览不废码 |
| `POST /invites/accept` | 提交 `kind, inviteId, previewRev, action, requestId`。单张通用码加确认凭据。动作依次对应 `establish`「接受并建立关系」、`join`「加入关系」、`separate`「另建一段」、`single`「仅加入这张清单」。另建前检查未暂停。打开已有关系只导航。接受成功返回目标 ID 和序号，按最新快照打开 |
| `POST /invites/decline` | 两种定向邀请提交 `kind, inviteId, requestId`，仅指定账号可拒绝。关系邀请同时废码。已终结不重复变更 |

预览版本绑定邀请、账号、确认动作和所有当前可见信息。审批换人、改名、成立或成员增减时复核最新版本，仍有效才返回更新后的预览。指定账号不匹配仅给「当前账号无法使用此邀请」，旧版单张码显示「邀请码已失效，请联系清单创建者」，已终止的关系邀约只给「邀请已失效」。终止时保留无内容的类型与摘要用于区分错误，禁止通过摘要反查原关系。无法识别的旧格式码按失效单张码处理。

<a id="resolution"></a>

## 5. 幂等与结果核对

1. 客户端在发送前持久化操作 ID 和原始意图。服务端用账号、操作 ID 定位，按协议批次、动作、对象 ID、原资格、必要版本、确认选项、目标与原文计算请求指纹。只有无序目标集合排序。换范围、修改输入、重新确认使用新 ID。去重与状态写入在同一事务完成。
2. 同 ID、同指纹只确认原结果。重读对象、重新取码须再次授权。权限已失只回传已处理状态，不回放原内容、旧名单或码。不同指纹拒绝。改名暂停等有业务副作用的冲突也保存确定结果。无业务变化的失败不得当作成功。
3. 结果不明时由原账号调用 `POST /operations/resolve`，参数为 `protocol, epoch, requestId`。此接口不执行原操作。V2 在同一写事务中查已提交回执。若确无此请求且处于已知批次，写入该 ID 的终止标记后才可返回 `not_committed`，迟来的原请求须拒绝。先到的写若已经成功，核对只会看到 `committed`。有已知冲突则返回 `rejected` 及原错误类型，刷新后重新确认。
4. V1 只允许在统一切换后核对有旧回执保障的操作。早期客户端未存批次时用 `protocol: 1` 和既有账号、服务地址、操作 ID 查询原成功键。旧请求已被全面阻断且回执完整时，缺键才能当作未提交。无可靠证据或过了可核对范围返回 `unknown`。查询超时也按未知处理。
5. 只有确认未成功的空白新增才可在失权后取回纯文字。已提交但对象随后消失仍属成功。无权访问时回执不附资源 ID。客户端不能自动重发、重建或对另一段同名关系执行。回执键及终止标记在允许客户端提交和核对的期间不可提前清除。

```json
{
  "epoch": "rollout-1",
  "requestId": "op-create-1",
  "outcome": "committed",
  "seq": 73,
  "resourceId": "t3"
}
```

## 6. 失败响应与客户端行为

```json
{
  "code": "audience_changed",
  "message": "成员已变化，请重新确认共享范围",
  "epoch": "rollout-1",
  "refresh": "state"
}
```

| HTTP 与 code | 三端处理 |
| --- | --- |
| 400 `invalid_name / invalid_target / invalid_scope`，413 `payload_too_large` | 留在原表单，说明字段错误。整组失败不创建半张清单或部分邀请 |
| 401 `session_expired` | 仅真正会话失效才退登录。登录失败另给 `invalid_credentials` |
| 403 `forbidden / wrong_account` | 无操作权则刷新能力。错账号只给通用提示，不展示邀请。不能据此清除所有草稿 |
| 403 `access_lost`，404 `object_unavailable` | 复核当前账号、请求归属和最新快照，按失效范围关闭旧页面与清理。目标不存在和无权探测不得泄露对象详情 |
| 409 `upgrade_required / epoch_changed` | 旧版提示更新。已支持新版但批次过时，清空旧确认并重新获取模式与授权快照。两者均保留有效会话 |
| 409 `name_conflict / name_changed / batch_paused` | 同人同名要求改名。并发改名保留输入和最新名。暂停整批等待发起人改名，原期限继续 |
| 409 `audience_changed / preview_changed / members_changed / ending_changed` | 有权则重新取范围、预览、接任人或终止摘要，明确确认后换新请求。不能直接以新版号重试 |
| 409 `already_established / last_member / separate_required` | 停止取消并提供进入关系、末人只提供解散、互邀收件人选择另建。均不能自动继续 |
| 409 `member_limit / already_member / invite_pending`，410 `invite_invalid / legacy_code_invalid` | 核对目标和邀请状态，已失效不回传旧内容。单张满员不消耗码 |
| 409 `lease_lost / content_changed`，423 `locked` | 保留输入，重新获锁和核对版本，仍可个人归档。失去访问资格时清理相关数据 |
| 409 `request_mismatch / request_closed` | 停止本次提交，核对原结果，不能换 ID 自动重放 |
| 503 `maintenance`、网络中断或无法解析 | 显示等待、重试或待核对。禁止用空集合代替权威快照 |

V2 的所有路由、读取、请求体大小检查和异常分支均返回相同的错误结构，避免沿用现有只给部分协作接口附加 `code` 的判断。头像成功仍是二进制。旧客户端可继续读取已有的错误文字字段，不能识别时由原渠道说明升级方式。
