# TogetherKeep 事项操作记录接口契约（v1）

状态：服务端与 iOS 已实现；Android、HarmonyOS 待同步。
适用服务：`service/server.py`。样例：`contracts/state/example.json`。术语见 [术语表](../GLOSSARY.md) 的「操作记录」。

## 0. 兼容原则

- 只增字段与端点，不改既有字段名、JSON 类型、排序和含义。旧客户端忽略未知字段即可。
- 新客户端必须容忍旧服务缺字段：`lastRecord`、`recordCount` 缺失时按「没有记录」处理。
- `POST /todos/{id}/check` 的请求与成功响应形状不变，不新增操作 ID。
- 快照只带每条事项的最新一条记录和总条数；全部历史通过新增端点按需获取。`/state` 每 2 秒轮询一次，而记录条数没有上限。

## 1. 操作记录

```json
{"id": "…", "actorId": "…", "actorName": "林夏", "action": "check", "at": 1764547202500}
```

- `action`：`check`（勾选）或 `uncheck`（取消勾选）。客户端遇到未知动作时按「操作」展示，不让整份快照解码失败。
- `at`：服务端记录的 Unix 毫秒整数，客户端按设备本地时区显示。
- `actorName`：读取时由服务解析的当前显示姓名，改名后旧记录也显示新名字。操作人可能已被移出清单，记录仍返回其 `actorId` 与 `actorName`，不返回头像；客户端按账号稳定取色显示姓名首字占位，与无头像成员的做法一致。

## 2. Todo 快照（`GET /state` 的 `todos[].items[]`）

每条事项新增两个字段，其余字段、排序和含义不变（事项仍按追加顺序排列）：

| 字段 | 类型 | 含义 |
| --- | --- | --- |
| `recordCount` | 整数 | 该事项的操作记录总条数；没有记录时为 0 |
| `lastRecord` | 记录对象或 `null` | 最近追加的一条记录；没有记录时为 `null` |

## 3. 新增端点

| 方法 | 路径 | 请求 | 成功响应 | 说明 |
| --- | --- | --- | --- | --- |
| GET | `/todos/{id}/records?itemId=<itemId>` | 无 | `{"records":[记录对象,…]}` | 该事项的全部记录，按追加顺序（最旧在前）；一次返回全部，不分页 |

错误体沿用旧接口的 `{"error":"中文提示"}`，不带 `code`：

| HTTP | 触发 |
| --- | --- |
| 400 | 缺少 `itemId`、为空或超过 128 字符 |
| 401 | 未登录或会话失效 |
| 403 | 调用者不是该清单的成员 |
| 404 | 事项不属于该清单，或不存在 |

## 4. 业务规则

1. **只在状态变化时记录**：`POST /todos/{id}/check` 仍发送明确的目标布尔值。只有事项的完成状态真正改变时才追加一条记录；目标状态与当前状态相同时不写记录并返回空对象。重试同一请求、或另一台设备在未刷新时发出相同的目标状态，都不会产生重复记录。
2. **记录与状态一致**：最后一条记录的 `action` 始终对应当前完成状态（`check` 对应已完成，`uncheck` 对应未完成）。
3. **不改变其他行为**：勾选不改变正文版本；其他会话持有编辑锁时仍返回 423 且不写记录；非成员返回 403。
4. **权限**：只有清单成员可读取记录。被邀请人接受前看不到事项，也就看不到记录。
5. **保留**：记录不设条数和时间上限。删除事项或清单时，其记录在同一事务内一并删除。
6. **旧数据**：升级前的事项没有记录，`recordCount` 为 0、`lastRecord` 为 `null`；升级后的第一次状态变化写入第一条记录。

## 5. 数据迁移（存量 SQLite）

只新增一张表，不给既有表加列：

```sql
CREATE TABLE IF NOT EXISTS item_records(
 id TEXT PRIMARY KEY, item TEXT NOT NULL REFERENCES items(id) ON DELETE CASCADE,
 actor TEXT NOT NULL REFERENCES users(id), action TEXT NOT NULL CHECK(action IN ('check','uncheck')),
 at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS item_records_by_item ON item_records(item);
```

- 升级：启动时 `CREATE TABLE IF NOT EXISTS`，幂等；既有事项无需回填。
- 回滚：旧服务忽略新表。旧服务删除事项或清单时，外键级联同样会删除记录，不留孤儿行。
- 再升级：再次启动新服务即可继续使用。

## 6. 客户端展示约定

- 详情页：每条事项下方始终显示最新一条记录。`recordCount > 1` 时提供「还有 N 条 · 展开」，展开后按时间倒序显示全部（调用第 3 节端点）。请求中显示「加载中…」，失败显示「加载失败 · 重试」，最新一条始终保留。
- 面板卡片：每条有记录的事项下方显示一行「操作人 + 动作」，不显示时间、头像和「（我）」；卡片最多预览 3 条事项。
- 全部记录只缓存在内存里；轮询发现 `recordCount` 变化时重新获取已展开事项的历史。
