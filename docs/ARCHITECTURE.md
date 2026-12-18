# TogetherKeep 三端架构

Android、iOS 与 HarmonyOS 各自使用原生界面。三端通过同一 HTTP API 访问账号、成员关系、清单、事项与锁。协作服务使用 Python 标准库和 SQLite；内测分发另使用 boto3 连接私有 S3 兼容对象存储。产品规则见 [PRD](PRD.md)，数据契约、启动与联调说明见[协作服务](../service/README.md)。

> 关系协作首版的目标架构见[技术方案](RELATIONSHIP_TECH_PLAN.md)、[V2 接口提案](../contracts/relationship-v2.md)和[开发任务](RELATIONSHIP_TASKS.md)。下文描述当前实现。

## 工程边界

| 工程 | 入口 | 责任 |
| --- | --- | --- |
| TogetherKeepAndroid | Kotlin、Jetpack Compose、MainActivity | Android 导航、生命周期、账号、草稿以及网络访问 |
| TogetherKeepiOS | Swift、SwiftUI、TogetherApp | iOS 面板、导航、账号、草稿以及网络访问 |
| TogetherKeepHarmony | ArkTS、ArkUI、EntryAbility 和 Index | HarmonyOS 页面、账号、草稿以及网络访问 |
| service | server.py、beta.py、beta_page.html | HTTP 鉴权、成员权限、事务、锁、提交回执、快照和内测分发授权 |
| templates、bin | 各平台生成器 | 生成独立的基础示例，便于创建其他项目 |

已有工程继续使用各自的 app 模块、应用 target 和 entry 模块，并按功能组织表现层、领域类型及数据访问。切换列表、卡片和筛选是设备上的展示状态。客户端以用户可见的快照渲染界面，服务器裁决所有共享数据的变更。

## 读写与同步

- 进入前台和成功写入后刷新，前台以约 2 秒间隔取得已提交状态。每次读取仅返回当前成员有权限的清单。
- 新增草稿在用户点「完成」前留在本机。网络超时后沿用原操作 ID 重试。服务端把写入和回执保存在同一个事务。
- 勾选发送明确的目标布尔值，服务器同时检查清单权限和其他会话的编辑锁。卡片和详情复用同一份事项状态。
- 勾选只在事项状态真正变化时追加一条操作记录。快照只带每条事项的最新一条记录和总条数，全部记录通过 `GET /todos/{id}/records` 按需获取，只缓存在客户端内存。取舍见 [ADR 0004](adr/0004-item-operation-records.md)。
- 现有事项先取得整张清单的锁和当前正文版本。保存校验成员、会话、租约及正文版本，事务内更新正文并释放锁。勾选不会单独改变正文版本。
- 锁绑定本次登录会话及不可猜测的租约值。同一账号在另一设备上有独立会话。客户端显示的编辑者姓名和 mine 值不能替代服务端校验。
- 失锁时重新取得最新快照，留存原草稿，冲突由用户确认处理。服务端使用自身时钟判断租约的 60 秒有效期。

## 内测分发边界

统一内测发布对应一个代码提交、语义化版本和 CI 构建号，Android、iOS、HarmonyOS 产物独立流转为上传中、可下载或失败。SQLite 只保存发布元数据；安装包由 CI 和测试设备通过短时预签名地址直连私有对象存储，不经过 Python 容器。S3 校验实际上传内容 SHA-256，服务按源 ETag 将临时对象条件复制为分代最终对象，可下载产物不可覆盖。

`/beta` 复用账号会话和部署配置中的内测名单。Android 下载 APK，iOS 通过动态 OTA manifest 安装 Ad Hoc IPA，HarmonyOS 下载 HAP 后在电脑用 `hdc` 安装。每端保留 3 个成功产物，失败记录保留 30 天。详细契约见[内测分发指南](INTERNAL_DISTRIBUTION.md)，直传取舍见 [ADR 0003](adr/0003-internal-beta-distribution.md)。

## 数据与验证

SQLite 持久化账号、会话摘要、清单、成员、事项、事项操作记录、邀请码摘要、租约、操作回执和内测发布元数据。写请求使用事务序列化，状态查询读取一致快照。邀请加入、移除成员与撤销其编辑权同样使用事务。账号密码使用随机盐和 PBKDF2-HMAC-SHA256 派生。

协作、操作记录与生成器回归测试在项目根目录运行 `python3 -m unittest discover -s tests -v`。端上构建与运行命令见各工程 README。设计稿中的两人演示数据用于展示交互，新注册账号从空面板开始。
