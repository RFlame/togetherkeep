# TogetherKeep · HarmonyOS

原生 ArkTS / ArkUI V2 客户端，包名为 `com.togetherkeep.hm`，使用 Stage 模型。编译配置为 HarmonyOS SDK 26.0.1，兼容 API 14 及以上。

## 运行

1. 用 DevEco Studio 打开 `TogetherKeepHarmony`，选择已配置的模拟器或已签名的测试设备，运行 entry 模块。
2. 登录页默认使用 `https://service-dprkqbfy.sealosbja.site`。注册账号，或者使用其他端已有的账号登录。密码至少 6 个字符。
3. 本地联调时，在项目根目录执行 `python3 service/server.py --host 0.0.0.0 --port 8787`，再把登录页地址改为电脑的局域网地址，例如 `http://192.168.1.23:8787`。

在仓库根目录用 macOS 的 Bash 或 Windows 的 Git Bash 构建调试 HAP。

```sh
bash .github/ci/build-harmony.sh
```

默认产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。真机运行需要在 DevEco Studio 中配置项目签名。对外部署服务时可在登录页使用 HTTPS 地址。

脚本会探测 macOS 应用包、Windows Program Files 下的华为安装目录和本机的 `D:/Huawei/DevEco Studio`。自定义路径用 `DEVECO_HOME` 指定，如需使用独立的 SDK，再设置 `DEVECO_SDK_HOME`。

### Windows CI

- runner 需要 `self-hosted`、`Windows` 和 `harmony` 标签，服务账号需要可用的 Git Bash、DevEco Studio 命令行工具（`hvigorw`、`ohpm`、Node 和 JBR）及 HarmonyOS SDK 26.0.1。用服务账号确认访问权限、许可已接受及依赖可下载；自定义目录通过该账号的环境变量提供。CI 构建未签名的调试 HAP，真机安装所需的证书、配置文件和私钥由维护者在受控环境另行配置。
- 公开仓库接入 runner 前，先将 fork 工作流审批设为所有外部贡献者都需批准，批准前检查工作流定义。runner 账号和工作目录应隔离，避免接触开发机凭据及生产签名密钥。完成配置并确认 runner 在线后，将 Actions 仓库变量 `HARMONY_RUNNER_ENABLED` 设为 `true`。
- `HarmonyOS validation` 由本仓库分支 push 或手动触发。PR 上的 `Repository CI` 在 GitHub 托管 runner 上查询同仓 PR 的 head SHA 对应的构建。若无法安排构建，维护者审核该 SHA 后可用 `ci:harmony-skip-approved` 豁免；更新提交时须重新审核标签。真实构建失败、取消或等候超时仍会失败。关闭 runner 变量可切回默认的「无构建则失败，已批准标签可豁免」模式。

## 标题和个人资料

- 在 Todo 详情点标题即可编辑。标题使用与事项相同的协作锁。保存或取消会释放锁，断线后锁自动过期，草稿保留在本机。创建者可在单列面板左滑清单、在详情左滑事项，点删除后再次确认。创建者不明的历史事项没有单独删除入口。
- 在面板左上角选择「账户 → 个人资料」，修改昵称、头像和性别。头像支持 JPEG 或 PNG，较大的图片会在本机调整后预览，上传的图片最多 256 KiB。登录继续使用原用户名。
- 在 Todo 的「成员」中点协作者姓名，可查看对方的姓名、头像及性别。资料页按当前共同 Todo 刷新，最后一个共同 Todo 解除后会清除显示。
- 运行联测前，将 `TOGETHERKEEP_SERVICE` 设为待测后端提交中的 `service/server.py`，将 `DEVECO_SDK_HOME` 设为 DevEco 的 SDK 目录。Todo 联测运行 `node --test TogetherKeepHarmony/tests/title-lease.test.cjs`。个人资料及成员资料联测另设 `TOGETHERKEEP_PROFILE_TEST=1`，运行 `node --test --test-name-pattern="profile" TogetherKeepHarmony/tests/title-lease.test.cjs`。可用 `PYTHON` 指定 Python 路径。

## 记录与协作

- 从「新建」创建私人 Todo，在详情页点「添加事项」，输入多行后点「完成」保存一条记录。点圆圈可切换事项完成状态。
- 面板支持全部、个人、协作和归档筛选。卡片默认双列，可用宽度达到 600 vp 后显示三列，列表始终单列。卡片预览前 5 项，超过 5 条才显示「查看全部 N 项」；点圆圈勾选，点正文打开详情。已完成事项和全部完成的非空清单立即移到各自分组的末尾，组内保持服务端顺序。
- 卡片与列表行显示创建者行「由 [头像] 名字 在 YYYY-MM-DD 创建」，创建时间缺失时省略时间；创建者是本人时显示「我」，卡片描边用强调色，列表行在行首加竖条。协作者头像叠放在卡片右上角、列表行进度上方，单人清单留空。
- 长按 0.5 秒卡片或列表行会原地高亮，松手后打开整个看板唯一的操作面板：协作、归档 / 取消归档、删除（仅创建者）、取消。面板的标题与动作都按被按的清单 id 重新读取。
- 创建者在详情页点「成员 → 生成邀请码」，可展示二维码、分享或长按复制同一份文字邀请码。邀请 24 小时内有效。
- 创建时可在「最近协作人」多选，也可在成员页输入对方的登录用户名发送定向邀请。待对方从「协作邀请」接受后才会加入清单。
- 对方登录同一服务，在面板点「账户 → 用邀请码加入」，输入邀请码，或点「扫描邀请二维码」让识别结果回填邀请码（识别成功不会自动加入）。点右上角「查看邀请」核对共享范围，再点「仅加入这张清单」才会加入；点「拒绝邀请」不发请求，邀请码不会被消耗。相机不可用时仍可手动输入。创建者可在成员页移除成员。
- 点已有事项时从服务端取得整张 Todo 的编辑锁。其他成员可查看已保存的内容和编辑者，在锁定期间仍可写新增事项草稿。应用前台每 2 秒同步清单，编辑时每 20 秒续约。服务端在停止续期 60 秒后释放锁。
- 编辑器点「取消」舍弃草稿，使用系统返回或「保留草稿并返回」保存到本机。重新进入 Todo 可继续草稿。保存超时后点「完成」可使用原请求 ID 重试；原事项版本改变时会显示最新内容，并要求确认合并。

## 完成顺序验证

在本目录使用 Node.js 22 或以上版本运行 `node --test tests/completion-order.test.cjs`。测试使用 DevEco Studio SDK 自带的 TypeScript 转译页面模型。自定义安装位置用 `DEVECO_SDK_HOME` 指定。

测试使用模拟仓库验证空清单、全完成、勾选与撤销、分组内的顺序、截取预览、筛选、按事项 ID 操作和前台接收协作者快照，并覆盖创建者判定（我 / 对方 / 创建者）、归档来源的记录与回落、本机清单消失时的归档提示、协作请求 401 结束会话、删除清单与移除本人时清理归档来源，以及加入流程（查看邀请 → 确认邀请 → 仅加入这张清单、拒绝邀请、扫码只回填、相机不可用）和按 `scopeKind` 划分个人 / 协作。手机和平板上的原生 UI、触控和真实双账号同步仍需设备验收。
