<!-- mobile-ui-report RUN-20261217-001542-2481 -->
# UI 回归报告 · RUN-20261217-001542-2481

**已结束**　2026-12-17 00:15:42 至 2026-12-17 00:55:21 +08:00

使用现有应用。iOS 和鸿蒙双向传播及去重有实测证据，双列卡片在长昵称下隐去动作。Android 前台识别受阻，三端验收未完成。

## 结果概览

| 总数 | PASS | FAIL | BLOCKED | REVIEW | NOT RUN |
|---|---|---|---|---|---|
| 80 | 15 | 3 | 22 | 7 | 33 |

- 尝试覆盖率（含阻塞）　47/80（58.8%）
- 有结论覆盖率　18/80（22.5%）
- 通过率（仅 PASS 与 FAIL）　15/18（83.3%）

## 范围与基线

- 范围　Mobile Lab MCP 三端定向回归，计划 67 项，补充 13 项。六方向分别计数，三端同步单列。观测耗时包含 Hub 传输，截图可能落后于控件树。部分步骤时间为证据复核入表时间。
- 基线　续测 RUN-20261217-000019-7869，限当前在机包，对照 dev a77bb94，对照 1d72725。未提交的验收资料按 baseline.json 固定，鸿蒙工作区有包名差异。
- 环境　在机应用无重装。使用默认服务的 iOS 和鸿蒙临时账号。服务接口仅用于临时数据、去重补证与清理，不代替 UI。

| 角色与来源 | 设备、系统与显示条件 | 应用版本、构建号与摘要 | 安装与前台 |
|---|---|---|---|
| Android 云真机 | ANA AN00 · Android | com.togetherkeep.android · 版本及摘要未知 | 首次进入原账号面板，未退出。用户授权后 Hub 应用列表 allowed=true，但前台识别仍报 SCOPE。末次会话 CANCELLED，设备 idle。 |
| iOS 云真机 | iPhone 13 Pro · iOS 26.6.1 | com.togetherkeep.ios · 1.0 (1)，前批用户重装，摘要未知 | 已退出原账号。临时账号首次密码错误，清空密码重填后进入空面板。 |
| HarmonyOS 云真机 | HUAWEI Pura 90 Pro Max · HarmonyOS 7.0.0.111 | com.togetherkeep.hm · 前批覆盖 1.0.0(1000000)，本次包摘要未知 | DNS 故障恢复后已使用专用账号进入面板。 |

## 结果矩阵

| 序号 | 用例或探索路径 | 平台、方向与配置 | 状态 | 结论与差异 |
|---|---|---|---|---|
| 1 | AUTH-001 | Android | BLOCKED | Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。 |
| 2 | AUTH-001 | iOS | PASS | 默认同步服务地址不变，两种模式空表单均禁用提交，注册显示密码至少 6 个字符，切回登录未提交。 |
| 3 | AUTH-001 | HarmonyOS | PASS | 临时账号退出后，空登录与注册表单均禁用提交，注册提示至少 6 个字符。切回登录，服务地址未变。 |
| 4 | ITEM-001 | Android | BLOCKED | Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。 |
| 5 | ITEM-001 | iOS | REVIEW | iPhone 新建并打开空清单。添加中文两行后重开，正文换行保留，只有一条，进度 0/1。 |
| 6 | ITEM-001 | HarmonyOS | BLOCKED | HDC 不接受用例规定的中文和换行。另以英文样本核验其他断言。 |
| 7 | B05/B22 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为空列表显示暂无事项，同设备换测试账号保留视图 |
| 8 | B05/B22 | iOS | NOT RUN | 未执行完整的换号和视图保留流程。仅有临时账号，无第二个可在同机登录的受控样本。 |
| 9 | B05/B22 | HarmonyOS | NOT RUN | 未执行完整的换号和视图保留流程。仅有临时账号，无第二个可在同机登录的受控样本。 |
| 10 | B24/B25 | Android | BLOCKED | Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。 |
| 11 | B24/B25 | iOS | REVIEW | 普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。未遍历 44×44 四角。 |
| 12 | B24/B25 | HarmonyOS | REVIEW | 普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。未遍历 44×44 四角。 |
| 13 | B27 标准 | Android | BLOCKED | Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。 |
| 14 | B27 标准 | iOS | REVIEW | 撤销后顺序、进度和最新记录正确。动作回执耗时 0.59 秒，首次可见画面回传共 3.38 秒，不足以确认 150 或 200 毫秒的动画时长。 |
| 15 | B27 标准 | HarmonyOS | REVIEW | 撤销后 Bag 恢复第 2 行，进度回到 0/4。采样无法确认过渡曲线和动画时长。 |
| 16 | B27 减弱 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为减弱动态设置下重排、动效变化和最终顺序，保留原设备设置 |
| 17 | B27 减弱 | iOS | BLOCKED | 未取得可核验的减弱动态环境，当前 MCP 应用范围内不能切换系统设置。 |
| 18 | B27 减弱 | HarmonyOS | BLOCKED | 未取得可核验的减弱动态环境，当前 MCP 应用范围内不能切换系统设置。 |
| 19 | R06/R09 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为隔离历史接口故障，首次和二次加载失败保留最新摘要、重试和迟到响应 |
| 20 | R06/R09 | iOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 21 | R06/R09 | HarmonyOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 22 | R05/R10/R12 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为受控数据，日期三种格式、未知动作回退、记录区竖线与完成色 |
| 23 | R05/R10/R12 | iOS | BLOCKED | 没有跨年或未知动作的受控历史，不修改共享服务和系统时间。 |
| 24 | R05/R10/R12 | HarmonyOS | BLOCKED | 没有跨年或未知动作的受控历史，不修改共享服务和系统时间。 |
| 25 | A10 发邀请 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为仅发送邀请返回 401，明确重登 |
| 26 | A10 发邀请 | iOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 27 | A10 发邀请 | HarmonyOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 28 | A11 续租 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为仅续租返回 401，明确重登 |
| 29 | A11 续租 | iOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 30 | A11 续租 | HarmonyOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 31 | Y06 收件箱 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为仅收件箱返回 401，明确重登 |
| 32 | Y06 收件箱 | iOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 33 | Y06 收件箱 | HarmonyOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 34 | A13 草稿 | Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为重新认证恢复时验证租约和版本，保留未提交草稿 |
| 35 | A13 草稿 | iOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 36 | A13 草稿 | HarmonyOS | BLOCKED | 默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。 |
| 37 | RECORD-001 | Android → iOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证 |
| 38 | RECORD-001 | Android → HarmonyOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证 |
| 39 | RECORD-001 | iOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证 |
| 40 | RECORD-001 | iOS → HarmonyOS | FAIL | 双列卡片 X 下方两端都只显示 13 字符昵称和省略号，完全看不到「取消勾选」。详情和服务历史正确。与两条 R03 同一缺陷。 |
| 41 | RECORD-001 | HarmonyOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证 |
| 42 | RECORD-001 | HarmonyOS → iOS | NOT RUN | 本方向未执行完整场景。双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证 |
| 43 | I05/I15 | Android → iOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证 |
| 44 | I05/I15 | Android → HarmonyOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证 |
| 45 | I05/I15 | iOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证 |
| 46 | I05/I15 | iOS → HarmonyOS | PASS | 在 Q2481R 的最近协作人中选中本批鸿蒙账号，回显待确认。鸿蒙收到对应邀请并接受，两端均显示 2 名成员。 |
| 47 | I05/I15 | HarmonyOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证 |
| 48 | I05/I15 | HarmonyOS → iOS | PASS | 成员页最近协作人显示云甲和完成，点邀请即提交，返回成员页显示待确认，iOS 收到对应邀请。 |
| 49 | INVITE-002 拒绝重邀 | Android → iOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围 |
| 50 | INVITE-002 拒绝重邀 | Android → HarmonyOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围 |
| 51 | INVITE-002 拒绝重邀 | iOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围 |
| 52 | INVITE-002 拒绝重邀 | iOS → HarmonyOS | NOT RUN | 本方向未执行完整场景。拒绝后重邀再撤回，双方可见范围 |
| 53 | INVITE-002 拒绝重邀 | HarmonyOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围 |
| 54 | INVITE-002 拒绝重邀 | HarmonyOS → iOS | PASS | 鸿蒙定向邀请被 iPhone 拒绝后出现已拒绝；重邀出现待确认；撤回后收件箱为空且 iPhone 无该清单。 |
| 55 | INVITE-002 过期及 I11 | Android → iOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回 |
| 56 | INVITE-002 过期及 I11 | Android → HarmonyOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回 |
| 57 | INVITE-002 过期及 I11 | iOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回 |
| 58 | INVITE-002 过期及 I11 | iOS → HarmonyOS | BLOCKED | 无本批已满 24 小时的邀请样本，未调整服务或设备时钟。 |
| 59 | INVITE-002 过期及 I11 | HarmonyOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回 |
| 60 | INVITE-002 过期及 I11 | HarmonyOS → iOS | BLOCKED | 无本批已满 24 小时的邀请样本，未调整服务或设备时钟。 |
| 61 | P07/P09/R11 | Android → iOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期 |
| 62 | P07/P09/R11 | Android → HarmonyOS | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期 |
| 63 | P07/P09/R11 | iOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期 |
| 64 | P07/P09/R11 | iOS → HarmonyOS | REVIEW | 测试账号改名后双方已展开历史更新。同地址头像在鸿蒙第 153 秒仍红，第 317 秒见蓝。中间会话结束，无连续两个缓存周期证据。 |
| 65 | P07/P09/R11 | HarmonyOS → Android | NOT RUN | 未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期 |
| 66 | P07/P09/R11 | HarmonyOS → iOS | NOT RUN | 本方向未执行完整场景。协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期 |
| 67 | SYNC-001 / Y07 | Android A · iOS B · HarmonyOS C | BLOCKED | Android 已授权，启动后仍有 LAUNCH\_FAILED 或 SCOPE，会话最终取消。未能让第三个账号上线。仅补证 iOS 和鸿蒙互相传播，三方顺序与持锁再保存未验。 |
| 68 | R01–R05 历史展示 | HarmonyOS | PASS | 勾选后标我，撤销后恢复顺序，展开显示先取消后勾选，首字和本地时间可见，收起恢复一行。 |
| 69 | R03 长昵称卡片可读性 | HarmonyOS | FAIL | Bag 下方只看见长名称和省略号，取消勾选整段不可见。 |
| 70 | B18/B19 预览阈值 | iOS | PASS | 前三条仅有采购牛奶、带袋、苹果，增加面包后出现查看全部 4 项。 |
| 71 | P07 同 URL 实图刷新 | HarmonyOS | REVIEW | 同一头像 URL 从红图换为蓝图。153 秒时仍红，317 秒时同一成员页已蓝。期间 Hub 返回 CANCELLED，无法确认持续前台首次变化时间。 |
| 72 | R01–R05 历史展示 | iOS | PASS | 详情显示操作人头像和本人标记，取消勾选排在勾选之前，点收起后回到最新一条。 |
| 73 | 协作邀请及入会 | iOS | PASS | iPhone 向本批鸿蒙账号发出定向邀请。鸿蒙看到标题及邀请人，接受后两端均为 2 名成员。 |
| 74 | R03 长昵称卡片可读性 | iOS | FAIL | 带袋下方显示被截断的名称，取消勾选完全不可见。 |
| 75 | R11 展开时成员改名 | iOS | PASS | 保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。 |
| 76 | R11 展开时成员改名 | HarmonyOS | PASS | 保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。 |
| 77 | 记录传播及展开刷新 iOS → HarmonyOS | iOS | PASS | 勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。 |
| 78 | 记录传播及展开刷新 HarmonyOS → iOS | HarmonyOS | PASS | 勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。 |
| 79 | B25 重叠归下行 | iOS | PASS | 普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。 |
| 80 | B25 重叠归下行 | HarmonyOS | PASS | 普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。 |

## 修复前后对照

| 序号 | 旧版本、结果与依据 | 本次 | 可比性与修复判断 |
|---|---|---|---|
| 1 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 2 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 3 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 4 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 5 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 6 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 未完成同条件修复确认。 |
| 7 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 8 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 9 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 10 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 11 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 12 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 13 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 14 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 15 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 16 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 17 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 18 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 19 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 20 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 21 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 22 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 23 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 24 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 25 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 26 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 27 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 28 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 29 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 30 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 31 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 32 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 33 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 34 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 35 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 36 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 37 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 38 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 39 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 40 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | FAIL | 未完成同条件修复确认。 |
| 41 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 42 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 43 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 44 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 45 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 46 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 47 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 48 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 49 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 50 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 51 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 52 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 53 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 54 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 55 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 56 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 57 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 58 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 59 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 60 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 前置条件未满足，不能判定在机功能。 |
| 61 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 62 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 63 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 64 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | REVIEW | 未完成同条件修复确认。 |
| 65 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 66 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | NOT RUN | 待核验 a77bb94 及可见行为 |
| 67 | 基线 1d72725 仅有源码对照，无本次同配置真机结论 | BLOCKED | 未完成同条件修复确认。 |
| 68 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 69 | 补充聚焦修复行为，原用例仍单列 | FAIL | 未完成同条件修复确认。 |
| 70 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 71 | 补充聚焦修复行为，原用例仍单列 | REVIEW | 未完成同条件修复确认。 |
| 72 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 73 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 74 | 补充聚焦修复行为，原用例仍单列 | FAIL | 未完成同条件修复确认。 |
| 75 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 76 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 77 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 78 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 79 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |
| 80 | 补充聚焦修复行为，原用例仍单列 | PASS | 符合本次在机行为预期，无法单凭版本号归因提交。 |

## 步骤与证据

### 1. AUTH-001 · Android

**BLOCKED**　Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。


### 2. AUTH-001 · iOS

**PASS**　默认同步服务地址不变，两种模式空表单均禁用提交，注册显示密码至少 6 个字符，切回登录未提交。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 登录 → 注册 → 登录 | 2026-12-17 00:19–00:20 +08:00 | 切换不触发提交 | 默认同步服务地址不变，两种模式空表单均禁用提交，注册显示密码至少 6 个字符，切回登录未提交。 | PASS | 注册并进入面板与登录按钮均为灰色，UI 树末行按钮不可用。<br>[I-login.png](evidence/I-login.png)<br>[I-reg.png](evidence/I-reg.png)<br>[I-back.png](evidence/I-back.png) |

### 3. AUTH-001 · HarmonyOS

**PASS**　临时账号退出后，空登录与注册表单均禁用提交，注册提示至少 6 个字符。切回登录，服务地址未变。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 空表单登录和注册往返 | 2026-12-17 00:54:53 +08:00 | 地址不变且没有提交 | 临时账号退出后，空登录与注册表单均禁用提交，注册提示至少 6 个字符。切回登录，服务地址未变。 | PASS | 禁用状态来自控件树，提示与地址来自截图<br>[H-login-end.png](evidence/H-login-end.png)<br>[H-reg-end.png](evidence/H-reg-end.png)<br>[H-back-end.png](evidence/H-back-end.png) |

### 4. ITEM-001 · Android

**BLOCKED**　Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。


### 5. ITEM-001 · iOS

**REVIEW**　iPhone 新建并打开空清单。添加中文两行后重开，正文换行保留，只有一条，进度 0/1。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 1–2 中文两行 | 2026-12-17 00:34:25 +08:00 | 新建为空，两行正文原样保存 | iPhone 新建并打开空清单。添加中文两行后重开，正文换行保留，只有一条，进度 0/1。 | REVIEW | 空态成员 1，保存后成员 2，重开显示已锁定 Todo、采购牛奶及第二行要无糖。<br>[I-empty.png](evidence/I-empty.png)<br>[I-multi.png](evidence/I-multi.png)<br>[I-open.png](evidence/I-open.png) |

### 6. ITEM-001 · HarmonyOS

**BLOCKED**　HDC 不接受用例规定的中文和换行。另以英文样本核验其他断言。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 1 新建 | 2026-12-17 00:22:33 +08:00 | 空详情及成员数 | 新建后打开 Q2481H，成员 1，暂无事项。其余断言待验证。 | REVIEW | 成员 · 1 与暂无事项<br>[H-empty.png](evidence/H-empty.png) |
| 2 中文多行 | 2026-12-17 00:23:26 +08:00 | 采购牛奶换行要无糖 | HDC 不接受用例规定的中文和换行。另以英文样本核验其他断言。 | BLOCKED | MCP act 返回 UNSUPPORTED，HDC 输入仅支持英文、数字和有限标点。 |

### 7. B05/B22 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为空列表显示暂无事项，同设备换测试账号保留视图


### 8. B05/B22 · iOS

**NOT RUN**　未执行完整的换号和视图保留流程。仅有临时账号，无第二个可在同机登录的受控样本。


### 9. B05/B22 · HarmonyOS

**NOT RUN**　未执行完整的换号和视图保留流程。仅有临时账号，无第二个可在同机登录的受控样本。


### 10. B24/B25 · Android

**BLOCKED**　Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。


### 11. B24/B25 · iOS

**REVIEW**　普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。未遍历 44×44 四角。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 重叠区点测 | 2026-12-17 00:36:12 +08:00 | 下行完成 | 距交界上方约 2pt 的点击仅切换下行带袋。详情及服务快照只有该项完成。 | REVIEW | 坐标 0.12308,0.32464。进度为 1/4，待核其他边界。<br>[I-card4.png](evidence/I-card4.png)<br>[I-boundary.png](evidence/I-boundary.png)<br>[I-reordered.png](evidence/I-reordered.png) |
| 混合行和详情外缘 | 2026-12-17 00:42:11 +08:00 | 只命中目标 | 普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。未遍历 44×44 四角。 | REVIEW | 核对 UI 与本批服务状态，未发现误勾选。<br>[I-card4.png](evidence/I-card4.png)<br>[I-boundary.png](evidence/I-boundary.png)<br>[I-reordered.png](evidence/I-reordered.png)<br>[I-undo.png](evidence/I-undo.png)<br>[I-1mix.png](evidence/I-1mix.png)<br>[I-mixed.png](evidence/I-mixed.png) |

### 12. B24/B25 · HarmonyOS

**REVIEW**　普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。未遍历 44×44 四角。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 重叠区点测 | 2026-12-17 00:27–00:28 +08:00 | 只切换下行 | 卡片第 1、2 行交界上方约 2vp 点击后，仅下行 Bag 完成并移至末尾，进度 1/4。热区外沿和带记录行待核。 | REVIEW | 1308×2880，归一化坐标 0.13226, 0.32934。卡片、详情及本人记录一致。<br>[H-four-card.png](evidence/H-four-card.png)<br>[H-boundary.png](evidence/H-boundary.png)<br>[H-reordered.png](evidence/H-reordered.png) |
| 混合行和详情外缘 | 2026-12-17 00:42:12 +08:00 | 只命中目标 | 普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。未遍历 44×44 四角。 | REVIEW | 核对 UI 与本批服务状态，未发现误勾选。<br>[H-four-card.png](evidence/H-four-card.png)<br>[H-boundary.png](evidence/H-boundary.png)<br>[H-reordered.png](evidence/H-reordered.png)<br>[H-board6.png](evidence/H-board6.png)<br>[H-mixed.png](evidence/H-mixed.png)<br>[H-stable.png](evidence/H-stable.png) |

### 13. B27 标准 · Android

**BLOCKED**　Android 测试账号准备受阻。首次在原账号面板，此后启动失败或前台范围校验失败，授权后仍返回 SCOPE。


### 14. B27 标准 · iOS

**REVIEW**　撤销后顺序、进度和最新记录正确。动作回执耗时 0.59 秒，首次可见画面回传共 3.38 秒，不足以确认 150 或 200 毫秒的动画时长。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 取消完成后重排 | 2026-12-17 00:36:36 +08:00 | 即时恢复原序并平滑过渡 | 撤销后顺序、进度和最新记录正确。动作回执耗时 0.59 秒，首次可见画面回传共 3.38 秒，不足以确认 150 或 200 毫秒的动画时长。 | REVIEW | 同一时钟观测，MCP 不提供带设备时间戳的录屏。<br>[I-undo-before.png](evidence/I-undo-before.png)<br>[I-undo.png](evidence/I-undo.png) |

### 15. B27 标准 · HarmonyOS

**REVIEW**　撤销后 Bag 恢复第 2 行，进度回到 0/4。采样无法确认过渡曲线和动画时长。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 勾选后重排并撤销 | 2026-12-17 00:36:36 +08:00 | 重排平滑、最终顺序恢复 | 撤销后 Bag 恢复第 2 行，进度回到 0/4。采样无法确认过渡曲线和动画时长。 | REVIEW | MCP 仅有离散截图，缺帧间时序。<br>[H-reordered.png](evidence/H-reordered.png)<br>[H-undo.png](evidence/H-undo.png) |

### 16. B27 减弱 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为减弱动态设置下重排、动效变化和最终顺序，保留原设备设置


### 17. B27 减弱 · iOS

**BLOCKED**　未取得可核验的减弱动态环境，当前 MCP 应用范围内不能切换系统设置。


### 18. B27 减弱 · HarmonyOS

**BLOCKED**　未取得可核验的减弱动态环境，当前 MCP 应用范围内不能切换系统设置。


### 19. R06/R09 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为隔离历史接口故障，首次和二次加载失败保留最新摘要、重试和迟到响应


### 20. R06/R09 · iOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 21. R06/R09 · HarmonyOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 22. R05/R10/R12 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为受控数据，日期三种格式、未知动作回退、记录区竖线与完成色


### 23. R05/R10/R12 · iOS

**BLOCKED**　没有跨年或未知动作的受控历史，不修改共享服务和系统时间。


### 24. R05/R10/R12 · HarmonyOS

**BLOCKED**　没有跨年或未知动作的受控历史，不修改共享服务和系统时间。


### 25. A10 发邀请 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为仅发送邀请返回 401，明确重登


### 26. A10 发邀请 · iOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 27. A10 发邀请 · HarmonyOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 28. A11 续租 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为仅续租返回 401，明确重登


### 29. A11 续租 · iOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 30. A11 续租 · HarmonyOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 31. Y06 收件箱 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为仅收件箱返回 401，明确重登


### 32. Y06 收件箱 · iOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 33. Y06 收件箱 · HarmonyOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 34. A13 草稿 · Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为重新认证恢复时验证租约和版本，保留未提交草稿


### 35. A13 草稿 · iOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 36. A13 草稿 · HarmonyOS

**BLOCKED**　默认服务没有本批专用故障注入环境，不能定向制造所需的接口异常或重认证条件。


### 37. RECORD-001 · Android → iOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证


### 38. RECORD-001 · Android → HarmonyOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证


### 39. RECORD-001 · iOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证


### 40. RECORD-001 · iOS → HarmonyOS

**FAIL**　双列卡片 X 下方两端都只显示 13 字符昵称和省略号，完全看不到「取消勾选」。详情和服务历史正确。与两条 R03 同一缺陷。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 单事项交替勾选 | 2026-12-17 00:49:51 +08:00 | 0/1 → 1/1 → 0/1，无需刷新 | 初态 X 未勾选且没有记录。iOS 勾选后，鸿蒙首次读到 1/1 的回包耗时 3.91 秒。鸿蒙撤销后 iOS 第 5.34 秒尚未读到，第 7.53 秒读到 0/1。 | PASS | 正反向均实测，耗时包含云端往返<br>[R-a-sender0.png](evidence/R-a-sender0.png)<br>[R-a-reader0.png](evidence/R-a-reader0.png)<br>[R-a-sender1.png](evidence/R-a-sender1.png)<br>[R-b-sender0.png](evidence/R-b-sender0.png)<br>[R-fold0.png](evidence/R-fold0.png)<br>[R-fold2.png](evidence/R-fold2.png) |
| 展开、同目标状态补证、收起 | 2026-12-17 00:50:28 +08:00 | 历史两条且无重复 | 两端倒序显示鸿蒙取消、iOS 勾选，只有本人操作标我。服务重复接收 done=false 后前后历史完全相同，仍 2 条，事项快照不变。UI 收起后显示还有 1 条。 | PASS | 实际请求前后对比 /records 和 /state，双端复查<br>[R-open0.png](evidence/R-open0.png)<br>[R-open2.png](evidence/R-open2.png)<br>[R-dup0.png](evidence/R-dup0.png)<br>[R-dup2.png](evidence/R-dup2.png)<br>[R-close0.png](evidence/R-close0.png)<br>[R-close2.png](evidence/R-close2.png) |
| 双端返回卡片 | 2026-12-17 00:53:44 +08:00 | 预览同时可见操作人和动作 | 双列卡片 X 下方两端都只显示 13 字符昵称和省略号，完全看不到「取消勾选」。详情和服务历史正确。与两条 R03 同一缺陷。 | FAIL | 同一事项对照<br>[R-card0.png](evidence/R-card0.png)<br>[R-board2.png](evidence/R-board2.png)<br>[R-dup0.png](evidence/R-dup0.png)<br>[R-dup2.png](evidence/R-dup2.png) |

### 41. RECORD-001 · HarmonyOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证


### 42. RECORD-001 · HarmonyOS → iOS

**NOT RUN**　本方向未执行完整场景。双账号交替勾选，两端卡片、详情、展开与收起，重复目标状态补证


### 43. I05/I15 · Android → iOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证


### 44. I05/I15 · Android → HarmonyOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证


### 45. I05/I15 · iOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证


### 46. I05/I15 · iOS → HarmonyOS

**PASS**　在 Q2481R 的最近协作人中选中本批鸿蒙账号，回显待确认。鸿蒙收到对应邀请并接受，两端均显示 2 名成员。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 从最近协作人发邀请 | 2026-12-17 00:52:37 +08:00 | 选中后返回成员页，对端可接收 | 在 Q2481R 的最近协作人中选中本批鸿蒙账号，回显待确认。鸿蒙收到对应邀请并接受，两端均显示 2 名成员。 | PASS | iOS 成员页、鸿蒙收件箱和双方详情<br>[R-pending.png](evidence/R-pending.png)<br>[R-incoming.png](evidence/R-incoming.png)<br>[R-offer.png](evidence/R-offer.png)<br>[R-a-sender0.png](evidence/R-a-sender0.png)<br>[R-a-reader0.png](evidence/R-a-reader0.png) |

### 47. I05/I15 · HarmonyOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为现有清单从最近协作人邀请，完成返回和收件方验证


### 48. I05/I15 · HarmonyOS → iOS

**PASS**　成员页最近协作人显示云甲和完成，点邀请即提交，返回成员页显示待确认，iOS 收到对应邀请。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 已有清单快捷邀请 | 2026-12-17 00:43:05 +08:00 | 显示完成，邀请后立即生效 | 成员页最近协作人显示云甲和完成，点邀请即提交，返回成员页显示待确认，iOS 收到对应邀请。 | PASS | H 端实际选择器只有本批账号云甲。对端标题 Q2481H。<br>[H-members.png](evidence/H-members.png)<br>[H-picker.png](evidence/H-picker.png)<br>[H-sent.png](evidence/H-sent.png)<br>[I-received.png](evidence/I-received.png) |

### 49. INVITE-002 拒绝重邀 · Android → iOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围


### 50. INVITE-002 拒绝重邀 · Android → HarmonyOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围


### 51. INVITE-002 拒绝重邀 · iOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围


### 52. INVITE-002 拒绝重邀 · iOS → HarmonyOS

**NOT RUN**　本方向未执行完整场景。拒绝后重邀再撤回，双方可见范围


### 53. INVITE-002 拒绝重邀 · HarmonyOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为拒绝后重邀再撤回，双方可见范围


### 54. INVITE-002 拒绝重邀 · HarmonyOS → iOS

**PASS**　鸿蒙定向邀请被 iPhone 拒绝后出现已拒绝；重邀出现待确认；撤回后收件箱为空且 iPhone 无该清单。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 发起 → 拒绝 → 重邀 → 撤回 | 2026-12-17 00:45:15 +08:00 | 双方状态一致，不取得清单访问权 | 鸿蒙定向邀请被 iPhone 拒绝后出现已拒绝；重邀出现待确认；撤回后收件箱为空且 iPhone 无该清单。 | PASS | 拒绝后只在鸿蒙显示已拒绝，重邀只有一条，撤回后双方均无待确认。<br>[I-reject0.png](evidence/I-reject0.png)<br>[I-rejected.png](evidence/I-rejected.png)<br>[H-declined.png](evidence/H-declined.png)<br>[H-again.png](evidence/H-again.png)<br>[I-again.png](evidence/I-again.png)<br>[H-withdrawn.png](evidence/H-withdrawn.png)<br>[I-withdrawn.png](evidence/I-withdrawn.png)<br>[I-verifyabsent.png](evidence/I-verifyabsent.png) |

### 55. INVITE-002 过期及 I11 · Android → iOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回


### 56. INVITE-002 过期及 I11 · Android → HarmonyOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回


### 57. INVITE-002 过期及 I11 · iOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回


### 58. INVITE-002 过期及 I11 · iOS → HarmonyOS

**BLOCKED**　无本批已满 24 小时的邀请样本，未调整服务或设备时钟。


### 59. INVITE-002 过期及 I11 · HarmonyOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为24 小时过期样本不可接受，待确认者仍能撤回


### 60. INVITE-002 过期及 I11 · HarmonyOS → iOS

**BLOCKED**　无本批已满 24 小时的邀请样本，未调整服务或设备时钟。


### 61. P07/P09/R11 · Android → iOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期


### 62. P07/P09/R11 · Android → HarmonyOS

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期


### 63. P07/P09/R11 · iOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期


### 64. P07/P09/R11 · iOS → HarmonyOS

**REVIEW**　测试账号改名后双方已展开历史更新。同地址头像在鸿蒙第 153 秒仍红，第 317 秒见蓝。中间会话结束，无连续两个缓存周期证据。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 昵称与头像刷新 | 2026-12-17 00:52:37 +08:00 | 展开历史更新且持续停留时头像自动更新 | 测试账号改名后双方已展开历史更新。同地址头像在鸿蒙第 153 秒仍红，第 317 秒见蓝。中间会话结束，无连续两个缓存周期证据。 | REVIEW | 默认服务的个人资料改动和真机画面<br>[I-renamed.png](evidence/I-renamed.png)<br>[H-renamed.png](evidence/H-renamed.png)<br>[H-red.png](evidence/H-red.png)<br>[H-sample150.png](evidence/H-sample150.png)<br>[H-blue.png](evidence/H-blue.png) |

### 65. P07/P09/R11 · HarmonyOS → Android

**NOT RUN**　未执行。Android 无法建立可控的前台测试会话。原计划为协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期


### 66. P07/P09/R11 · HarmonyOS → iOS

**NOT RUN**　本方向未执行完整场景。协作人改名和同地址换头像，已展开历史、保存后刷新、持续停留和重进，观察两个 300 秒缓存周期


### 67. SYNC-001 / Y07 · Android A · iOS B · HarmonyOS C

**BLOCKED**　Android 已授权，启动后仍有 LAUNCH\_FAILED 或 SCOPE，会话最终取消。未能让第三个账号上线。仅补证 iOS 和鸿蒙互相传播，三方顺序与持锁再保存未验。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 三端同时在线 | 2026-12-17 00:54:53 +08:00 | 三个独立账号进入同一协作流程 | Android 已授权，启动后仍有 LAUNCH\_FAILED 或 SCOPE，会话最终取消。未能让第三个账号上线。仅补证 iOS 和鸿蒙互相传播，三方顺序与持锁再保存未验。 | BLOCKED | 两端旁证仅用于缩小范围，不替代三端判定<br>[I-three-records.png](evidence/I-three-records.png)<br>[H-three-records.png](evidence/H-three-records.png)<br>[I-stable.png](evidence/I-stable.png)<br>[H-stable.png](evidence/H-stable.png) |

### 68. R01–R05 历史展示 · HarmonyOS

**PASS**　勾选后标我，撤销后恢复顺序，展开显示先取消后勾选，首字和本地时间可见，收起恢复一行。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 同一事项先勾后撤，再展开和收起 | 2026-12-17 00:30:36 +08:00 | 倒序两条，独立展开，不进编辑 | 勾选后标我，撤销后恢复顺序，展开显示先取消后勾选，首字和本地时间可见，收起恢复一行。 | PASS | Bag 恢复第二行。本人取消 00:29，勾选 00:27。<br>[H-reordered.png](evidence/H-reordered.png)<br>[H-undo.png](evidence/H-undo.png)<br>[H-expanded.png](evidence/H-expanded.png)<br>[H-collapsed.png](evidence/H-collapsed.png) |

### 69. R03 长昵称卡片可读性 · HarmonyOS

**FAIL**　Bag 下方只看见长名称和省略号，取消勾选整段不可见。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 撤销后回到双列卡片 | 2026-12-17 00:31:34 +08:00 | 操作人和动作同时可见 | Bag 下方只看见长名称和省略号，取消勾选整段不可见。 | FAIL | 控件树包含取消勾选，1308×2880 截图实显示 qa7869hfeeb42…，无动作词。详情能看到动作。<br>[H-card-actor.png](evidence/H-card-actor.png)<br>[H-expanded.png](evidence/H-expanded.png) |

### 70. B18/B19 预览阈值 · iOS

**PASS**　前三条仅有采购牛奶、带袋、苹果，增加面包后出现查看全部 4 项。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 3→4 条阈值 | 2026-12-17 00:35:35 +08:00 | 第 4 条增加入口而不进入预览 | 前三条仅有采购牛奶、带袋、苹果，增加面包后出现查看全部 4 项。 | PASS | 同一清单 iOS 卡片 0/3 与 0/4<br>[I-card3.png](evidence/I-card3.png)<br>[I-card4.png](evidence/I-card4.png) |

### 71. P07 同 URL 实图刷新 · HarmonyOS

**REVIEW**　同一头像 URL 从红图换为蓝图。153 秒时仍红，317 秒时同一成员页已蓝。期间 Hub 返回 CANCELLED，无法确认持续前台首次变化时间。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 同路径换图 | 2026-12-17 00:36:12 +08:00 | 缓存到期后自动变为蓝色 | 更换前显示红色。服务更新后首个采样与第二个采样仍为红色。 | REVIEW | 服务接口仅准备测试图。校验 avatarUrl 未变化，界面头像中心颜色为 RGB 235,37,37。<br>[H-red.png](evidence/H-red.png)<br>[H-sample15.png](evidence/H-sample15.png)<br>[H-sample150.png](evidence/H-sample150.png) |
| 缓存期后回看 | 2026-12-17 00:38:28 +08:00 | 同一页面更新为蓝色 | 同一头像 URL 从红图换为蓝图。153 秒时仍红，317 秒时同一成员页已蓝。期间 Hub 返回 CANCELLED，无法确认持续前台首次变化时间。 | REVIEW | 00:32:53 换图，服务图色 37,91,238。00:35:26 仍红，00:38:10 重连未手动切页，头像中心为 37,91,238。<br>[H-red.png](evidence/H-red.png)<br>[H-sample150.png](evidence/H-sample150.png)<br>[H-blue.png](evidence/H-blue.png) |

### 72. R01–R05 历史展示 · iOS

**PASS**　详情显示操作人头像和本人标记，取消勾选排在勾选之前，点收起后回到最新一条。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 勾选、撤销、展开、收起 | 2026-12-17 00:37:23 +08:00 | 倒序显示 2 条且不进入编辑 | 详情显示操作人头像和本人标记，取消勾选排在勾选之前，点收起后回到最新一条。 | PASS | 取消勾选在 00:36，勾选在 00:35。<br>[I-reordered.png](evidence/I-reordered.png)<br>[I-undo.png](evidence/I-undo.png)<br>[I-expanded.png](evidence/I-expanded.png)<br>[I-collapsed.png](evidence/I-collapsed.png) |

### 73. 协作邀请及入会 · iOS

**PASS**　iPhone 向本批鸿蒙账号发出定向邀请。鸿蒙看到标题及邀请人，接受后两端均为 2 名成员。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 跨端入会 | 2026-12-17 00:37:23 +08:00 | 收件侧见标题、接受后进入 | iPhone 向本批鸿蒙账号发出定向邀请。鸿蒙看到标题及邀请人，接受后两端均为 2 名成员。 | PASS | iOS 待确认、鸿蒙收件侧和详情、iOS 详情。<br>[I-pending.png](evidence/I-pending.png)<br>[H-invite.png](evidence/H-invite.png)<br>[H-shared-empty.png](evidence/H-shared-empty.png)<br>[I-multi.png](evidence/I-multi.png) |

### 74. R03 长昵称卡片可读性 · iOS

**FAIL**　带袋下方显示被截断的名称，取消勾选完全不可见。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 回到六项清单的卡片 | 2026-12-17 00:38:17 +08:00 | 同时读出操作人和动作 | 带袋下方显示被截断的名称，取消勾选完全不可见。 | FAIL | 详情展开可读，双列卡片上的长名称挤掉整个动作词。<br>[I-card6.png](evidence/I-card6.png)<br>[I-expanded.png](evidence/I-expanded.png) |

### 75. R11 展开时成员改名 · iOS

**PASS**　保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 三条历史期间改名 | 2026-12-17 00:39:59 +08:00 | 已加载的全部记录都更新 | 保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。 | PASS | 测试资料由服务接口更改。未操作界面，重新观察，动作依次为勾选、取消勾选、勾选。<br>[I-three-records.png](evidence/I-three-records.png)<br>[I-renamed.png](evidence/I-renamed.png) |

### 76. R11 展开时成员改名 · HarmonyOS

**PASS**　保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 三条历史期间改名 | 2026-12-17 00:40:00 +08:00 | 已加载的全部记录都更新 | 保持展开并将测试昵称改为云甲，三条记录都改为新名字，未改变条数。 | PASS | 测试资料由服务接口更改。未操作界面，重新观察，动作依次为勾选、取消勾选、勾选。<br>[H-three-records.png](evidence/H-three-records.png)<br>[H-renamed.png](evidence/H-renamed.png) |

### 77. 记录传播及展开刷新 iOS → HarmonyOS · iOS

**PASS**　勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 读端不手动刷新 | 2026-12-17 00:40:43 +08:00 | 最终进度和记录同步 | 勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。 | PASS | 两端只有本人记录带我，切换顺序一致。首次可见时刻受回传延迟影响。<br>[I-three-records.png](evidence/I-three-records.png)<br>[H-three-records.png](evidence/H-three-records.png)<br>[I-stable.png](evidence/I-stable.png)<br>[H-stable.png](evidence/H-stable.png) |

### 78. 记录传播及展开刷新 HarmonyOS → iOS · HarmonyOS

**PASS**　勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 读端不手动刷新 | 2026-12-17 00:40:43 +08:00 | 最终进度和记录同步 | 勾选后两端进度 1/6、最新为云甲；鸿蒙撤销后两端均为 0/6，展开状态自动增加为四条。 | PASS | 两端只有本人记录带我，切换顺序一致。首次可见时刻受回传延迟影响。<br>[I-three-records.png](evidence/I-three-records.png)<br>[H-three-records.png](evidence/H-three-records.png)<br>[I-stable.png](evidence/I-stable.png)<br>[H-stable.png](evidence/H-stable.png) |

### 79. B25 重叠归下行 · iOS

**PASS**　普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 两组交叠点 | 2026-12-17 00:42:12 +08:00 | 上行不变，下行改变 | 普通行交界点仅改变带袋，带记录行与普通行交界仅改变面包。详情左侧距中心 20pt 可撤销。 | PASS | 归一化坐标 (0.12308,0.32464) 与 (0.12308,0.37572)<br>[I-card4.png](evidence/I-card4.png)<br>[I-boundary.png](evidence/I-boundary.png)<br>[I-reordered.png](evidence/I-reordered.png)<br>[I-undo.png](evidence/I-undo.png)<br>[I-1mix.png](evidence/I-1mix.png)<br>[I-mixed.png](evidence/I-mixed.png) |

### 80. B25 重叠归下行 · HarmonyOS

**PASS**　普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。

| 步骤与尝试 | 角色、时间和耗时 | 操作与预期 | 实际观察 | 状态 | 证据 |
|---|---|---|---|---|---|
| 两组交叠点 | 2026-12-17 00:42:12 +08:00 | 上行不变，下行改变 | 普通行交界点仅改变 Bag，带记录行与普通行交界仅改变苹果。详情左侧距中心约 19vp 可撤销。 | PASS | 归一化坐标 (0.13226,0.32934) 与 (0.13073,0.38095)<br>[H-four-card.png](evidence/H-four-card.png)<br>[H-boundary.png](evidence/H-boundary.png)<br>[H-reordered.png](evidence/H-reordered.png)<br>[H-board6.png](evidence/H-board6.png)<br>[H-mixed.png](evidence/H-mixed.png)<br>[H-stable.png](evidence/H-stable.png) |

## 问题与收尾

- 原始结论与问题　同一问题触发 3 条失败。两端双列卡片在长昵称下丢失动作，详情正确。鸿蒙初始 DNS 故障已恢复。Hub 的 PASS 只覆盖该会话登记的检查，CANCELLED 或 BLOCKED 也不直接判定为产品故障。详细对照见 focus.md。<br>Android · Hub REVIEW · https://hub-ksbgekvv.sealosbja.site/?report=9a32472a-d6e8-4d10-a3b6-de3bc78fe5bc<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=ce4d026b-3051-48b0-b965-6f05498f2389<br>Android · Hub CANCELLED · https://hub-ksbgekvv.sealosbja.site/?report=e3b1e7fe-4f66-4314-a734-0e65c34c9b82<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=533c9eeb-7e3c-432a-b9f6-d70ba1015dc2<br>HarmonyOS · Hub CANCELLED · https://hub-ksbgekvv.sealosbja.site/?report=e6f3264b-faed-4c07-801d-bbf6045c0af0<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=e4495bfc-8fb4-4276-97e5-b0f56c137936<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=50685192-2e68-45d8-af01-a5a957378155<br>HarmonyOS · Hub CANCELLED · https://hub-ksbgekvv.sealosbja.site/?report=d719f6b4-cbc5-4e90-9e3f-aa374ded2cab<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=dbc9d523-11e6-4c00-8680-bf691b53076e<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=d91e1df1-6157-4f4f-9961-e525a3fa99e7<br>Android · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=0c9a9de2-2fc1-42bf-acbc-2d997360c57e<br>HarmonyOS · Hub CANCELLED · https://hub-ksbgekvv.sealosbja.site/?report=ed102cc1-cf74-4530-90a7-0bcfb1b20c84<br>Android · Hub CANCELLED · https://hub-ksbgekvv.sealosbja.site/?report=6da8cfff-2808-44d1-a1d9-a02452073ad5<br>iOS · Hub BLOCKED · https://hub-ksbgekvv.sealosbja.site/?report=00f114ae-18c3-4806-8c1b-96e87babaf21<br>iOS · Hub PASS · https://hub-ksbgekvv.sealosbja.site/?report=e42e46a2-b238-474f-99ae-1445bca2c84b<br>HarmonyOS · Hub PASS · https://hub-ksbgekvv.sealosbja.site/?report=a915a54d-903d-42e3-a1d1-000e4ce9d5ca
- 清理与释放　三台设备均已释放，Hub 复核 idle。iOS 和鸿蒙已退出临时账号，iPhone 原账号需本人重新登录。Android 原账号未退出。删除本批三张清单并确认双端空面板，恢复 iOS 测试资料，注销测试 API 会话。保留两个测试账号，服务未提供删除账号接口。
- 未决项与下一步　优先排查 ANA AN00 的应用前台范围识别，恢复后补三端 Y07 和 Android 方向。修复卡片动作不可见，随后安排连续头像采样、动画录屏和隔离故障场景。
