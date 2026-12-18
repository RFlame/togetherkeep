# 相互记 · 三端复验计划

[交互矩阵](feature-matrix.html)　[差异清单](differences.md)　[静态扫描说明](scan-summary.md)

**本次只做源码审计。下列验证均未运行，状态统一为 NOT RUN。** 现有用例可在本地设备或云真机执行，使用相同的业务正文。先记录客户端构建、服务版本、设备和方向，代码快照与已安装包不同时需单独说明。

## 优先验证的场景

| 顺序 | 平台和起点 | 操作及应保留的证据 | 验收依据 |
|---|---|---|---|
| 1 | 三端独立清单 | 添加至 3、4、6 项各截卡片，勾选 B，切至列表再返回，核对 A、C、D。 | ITEM-001。上限 3，第四项起可查看全部，详情仍有 6 项。 |
| 2 | 两账号共享单项清单，跑六方向 | A 勾选，B 取消。留存卡片、详情、展开及收起画面。 | RECORD-001。卡片只显示操作人和动作，详情标出本人，展开后 B 在 A 前。 |
| 3 | 三端三个账号均在前台 | A 邀请 B、C。B 先加入并新增 X、Y。C 接受后勾选 X。B 改 Y 暂停再保存。记录首次可见时间。 | SYNC-001。加入前隔离，加入后三人、1/2、Y 在前、操作人为 C。其他端先只读再见新正文。 |
| 4 | 三端轮换创建人和普通成员 | 检查待确认、已拒绝、已过期三组的操作。独立样本测试两种角色撤回过期邀请。 | INVITE-002 加 I11。撤回后双方消失，不误发重邀。S12 重复请求先留存返回码。 |
| 5 | 三端各一份独立测试会话 | 令持锁会话失效，分别控制快照、邀请、续租、收件箱先出现 401。记录首次提示、退出和重登状态。 | AUTH-005 加 A10、A11、Y06。旧会话不可保存，需要明确重登提示。 |
| 6 | 鸿蒙先持锁，另一端作对照，再互换 | 会话失效后重新认证并恢复旧草稿。另用断网样本让 B 在锁到期后修改正文。 | AUTH-005、DRAFT-001。重新核对租约，冲突时并列两版，不自动覆盖。 |
| 7 | iOS 已展开两条操作历史 | 另一端产生第三条，保持快照正常，仅令历史读取失败，再重试。另用相同条数样本只改名。 | R09、R11 补测。失败期间仍显示最新动作，恢复后顺序及当前姓名正确。 |
| 8 | 三端已有清单，预置非成员最近协作人 | 从成员页尝试选择和直接邀请，另按账号邀请作对照。 | I05、I15 补测。分开记录创建时和已有清单中的入口。 |
| 9 | 资料编辑者和观察者轮换平台 | 同路径换头像，记录首帧、轮询后、重进及缓存过期画面，再测加载失败与改名。 | PROFILE-001、P07、P09。资料同步，失败按首字回退且底色稳定。 |
| 10 | 窄屏和宽屏、深浅色、读屏 | 点击详情勾选边缘和相邻卡片行重叠区域，记录命中目标。测长按、只读锁、减弱动态和空清单。 | B22–B27、B30。每次只触发一次，命中正确。声明尺寸与实际响应范围单独记。 |
| 11 | 同一设备分批切换测试账号 | A 选列表，B 登录。另测注册后退出、粘贴含空格码、保留草稿后开另一事项。 | B05 按设备偏好核对。A17、Q07、T12 只记录观察结果。 |
| 12 | 授权隔离服务 | 针对同一次写入模拟响应丢失，独立检查创建回滚、满员、被移除会话、历史读取和重复撤回。 | ITEM-002、INVITE-003、MEMBER-001、RECORD-002 及 S01–S18。只保存脱敏回执和前后数量。 |

## 执行范围

- [核心回归](../../../acceptance/suites/core.md) 按当前套件展开 182 项，覆盖 26 条业务用例。双端按三个方向轮换。
- [跨端协作](../../../acceptance/suites/cross-platform.md) 按套件展开 212 项。双端分别跑 Android→iOS、iOS→Android、Android→鸿蒙、鸿蒙→Android、iOS→鸿蒙、鸿蒙→iOS。两套方案有重叠，不能直接相加。
- 新增补测独立记录，不改写原用例。扫码成功需要真实光学条件。故障分支限在可控的隔离环境复现，缺少条件时标 BLOCKED，证据不足标 REVIEW。
- [执行与判定](../../../docs/UI_AUTOMATION.md)　[数据与分支](../../../acceptance/fixtures/test-data.md)　[故障条件](../../../acceptance/fixtures/fault-scenarios.md)

## 用例反查

编号表示最直接相关的源码判断，实际执行仍需覆盖用例各分支。

| 业务用例 | 关联矩阵行 | 本次运行 |
|---|---|---|
| [ARCHIVE-001　个人归档和来源恢复](../../../acceptance/cases/ARCHIVE-001.md) | B06、B07、B16、D01、D02、D03、D04、S18 | NOT RUN |
| [AUTH-001　登录与注册切换](../../../acceptance/cases/AUTH-001.md) | A01、A02、A06、A16 | NOT RUN |
| [AUTH-002　真实登录与创建个人清单](../../../acceptance/cases/AUTH-002.md) | B01、B07 | NOT RUN |
| [AUTH-003　真实注册与重复用户名](../../../acceptance/cases/AUTH-003.md) | A02、A05、S02 | NOT RUN |
| [AUTH-004　错误密码、空输入与长度边界](../../../acceptance/cases/AUTH-004.md) | A03、A04、A05 | NOT RUN |
| [AUTH-005　会话失效与重新登录](../../../acceptance/cases/AUTH-005.md) | A09、A10、A11、A13、Y06、S01 | NOT RUN |
| [COLLAB-001　个人隔离与手输邀请码加入](../../../acceptance/cases/COLLAB-001.md) | A12、Q06、S04 | NOT RUN |
| [DELETE-001　创建者删除及持锁保护](../../../acceptance/cases/DELETE-001.md) | B16、Y05、D05、D06、D07、D09、D10、S13、S16 | NOT RUN |
| [DELETE-002　非事项创建者删除限制](../../../acceptance/cases/DELETE-002.md) | D07、D08、D09、S17 | NOT RUN |
| [DRAFT-001　失锁后对照草稿与最新正文](../../../acceptance/cases/DRAFT-001.md) | T13、T14、T15、T17、Y04 | NOT RUN |
| [INVITE-001　创建时邀请两名最近协作人](../../../acceptance/cases/INVITE-001.md) | P08、I01、I02、I06、I07、I08、S06 | NOT RUN |
| [INVITE-002　拒绝、再邀请、撤回与过期](../../../acceptance/cases/INVITE-002.md) | I04、I09、I10、I11、I12、S08、S10、S11 | NOT RUN |
| [INVITE-003　无效受邀人与创建回滚](../../../acceptance/cases/INVITE-003.md) | I02、I03、I04、S05 | NOT RUN |
| [ITEM-001　多行事项与完成状态](../../../acceptance/cases/ITEM-001.md) | B01、B04、B08、B18、B19、B20、B21、T01、T04、T05、T07 | NOT RUN |
| [ITEM-002　新增响应丢失后重试](../../../acceptance/cases/ITEM-002.md) | T03、T16、S13 | NOT RUN |
| [ITEM-003　空白事项禁止提交](../../../acceptance/cases/ITEM-003.md) | T02 | NOT RUN |
| [LOCK-001　同时抢锁与释放接手](../../../acceptance/cases/LOCK-001.md) | B23、T07、T08、T09、T11、Y02、S03 | NOT RUN |
| [LOCK-002　同账号双设备编辑互斥](../../../acceptance/cases/LOCK-002.md) | A13、T11、Y02、Y03、S01、S03 | NOT RUN |
| [MEMBER-001　移除成员后旧页面与旧租约失权](../../../acceptance/cases/MEMBER-001.md) | Y05、I14、S04 | NOT RUN |
| [PROFILE-001　个人资料同步与头像回退](../../../acceptance/cases/PROFILE-001.md) | P01、P02、P03、P04、P05、P07、P08、P09、B14 | NOT RUN |
| [RECORD-001　双方交替勾选与操作历史](../../../acceptance/cases/RECORD-001.md) | R01、R02、R03、R04、R05、R06、R07、S14 | NOT RUN |
| [RECORD-002　删除事项后清理历史](../../../acceptance/cases/RECORD-002.md) | R08、S15、S16 | NOT RUN |
| [SCAN-001　真机扫码回填与确认加入](../../../acceptance/cases/SCAN-001.md) | Q01、Q02、Q03、Q04 | NOT RUN |
| [SCAN-002　扫码失败回退与无效邀请](../../../acceptance/cases/SCAN-002.md) | Q02、Q04、Q05、Q06、I16、S07 | NOT RUN |
| [SYNC-001　三端同时在线协作](../../../acceptance/cases/SYNC-001.md) | B21、T04、Y01、Y07、R02、R03 | NOT RUN |
| [TITLE-001　成员编辑标题与共享锁](../../../acceptance/cases/TITLE-001.md) | T10、T15 | NOT RUN |
