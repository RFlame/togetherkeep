# TogetherKeep · HarmonyOS

原生 ArkTS / ArkUI V2 客户端，包名为 `com.togetherkeep.harmony`，使用 Stage 模型。编译配置为 HarmonyOS SDK 26.0.1，兼容 API 14 及以上。

## 运行

1. 用 DevEco Studio 打开 `TogetherKeepHarmony`，选择已配置的模拟器或已签名的测试设备，运行 entry 模块。
2. 登录页默认使用 `https://service-dprkqbfy.sealosbja.site`。注册账号，或者使用其他端已有的账号登录。密码至少 6 个字符。
3. 本地联调时，在项目根目录执行 `python3 service/server.py --host 0.0.0.0 --port 8787`，再把登录页地址改为电脑的局域网地址，例如 `http://192.168.1.23:8787`。

在 macOS 上可用 DevEco Studio 自带命令行构建调试 HAP。

```sh
deveco='/Applications/DevEco-Studio.app/Contents'
export DEVECO_SDK_HOME="$deveco/sdk"
export JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$deveco/tools/ohpm/bin:$deveco/tools/hvigor/bin:$PATH"
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

默认产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。真机运行需要在 DevEco Studio 中配置项目签名。对外部署服务时可在登录页使用 HTTPS 地址。

## 标题和个人资料

- 在 Todo 详情选择「编辑标题」。编辑使用与事项相同的协作锁。保存或取消会释放锁，断线后锁自动过期，草稿保留在本机。删除入口分别显示给 Todo 和事项的创建者。创建者不明的历史事项没有单独删除入口。
- 从面板的「账号」查看个人资料，或选择「编辑个人资料」修改姓名、头像和性别。头像支持 JPEG 或 PNG，较大的图片会在本机调整后预览，上传的图片最多 256 KiB。登录继续使用原用户名。
- 在 Todo 的「成员」中点协作者姓名，可查看对方的姓名、头像及性别。资料页按当前共同 Todo 刷新，最后一个共同 Todo 解除后会清除显示。
- 运行联测前，将 `TOGETHERKEEP_SERVICE` 设为待测后端提交中的 `service/server.py`，将 `DEVECO_SDK_HOME` 设为 DevEco 的 SDK 目录。Todo 联测运行 `node --test TogetherKeepHarmony/tests/title-lease.test.cjs`。个人资料及成员资料联测另设 `TOGETHERKEEP_PROFILE_TEST=1`，运行 `node --test --test-name-pattern="profile" TogetherKeepHarmony/tests/title-lease.test.cjs`。可用 `PYTHON` 指定 Python 路径。

## 记录与协作

- 从「新建」创建私人 Todo，在详情页点「添加事项」，输入多行后点「完成」保存一条记录。点圆圈可切换事项完成状态。
- 面板支持全部、个人、协作筛选。卡片和列表都把已完成的 Todo 放在后面。Todo 至少有一条事项且全部勾选才算已完成。详情将已勾选事项后置，卡片取同一顺序的前 3 项，可直接点事项行勾选。各组沿用服务端快照内的相对顺序。点标题或「查看全部」打开详情。「列表视图」与「卡片视图」切换后记住选择。
- 创建者在详情页点「邀请协作」或「成员」，点「生成邀请码」后可展示二维码，或长按复制下方的 16 位邀请码。邀请 24 小时内有效。
- 对方登录同一服务，在面板点「加入协作」→「扫描邀请二维码」，识别后点「确认加入」。也可直接输入邀请码，或在扫码取消、相机不可用时手动输入。创建者可在成员页移除成员。
- 点已有事项时从服务端取得整张 Todo 的编辑锁。其他成员可查看已保存的内容和编辑者，在锁定期间仍可写新增事项草稿。应用前台每 2 秒同步清单，编辑时每 20 秒续约。服务端在停止续期 60 秒后释放锁。
- 编辑器点「取消」舍弃草稿，使用系统返回或「保留草稿并返回」保存到本机。重新进入 Todo 可继续草稿。保存超时后点「完成」可使用原请求 ID 重试；原事项版本改变时会显示最新内容，并要求确认合并。

## 完成顺序验证

在本目录使用 Node.js 22 或以上版本运行 `node --test tests/completion-order.test.cjs`。测试使用 DevEco Studio SDK 自带的 TypeScript 转译页面模型。自定义安装位置用 `DEVECO_SDK_HOME` 指定。

测试使用模拟仓库验证空清单、全完成、勾选与撤销、分组内的顺序、截取预览、筛选、按事项 ID 操作和前台接收协作者快照。手机和平板上的原生 UI、触控和真实双账号同步仍需设备验收。
