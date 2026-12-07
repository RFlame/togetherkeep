# TogetherKeep · HarmonyOS

原生 ArkTS / ArkUI V2 客户端，包名为 `com.togetherkeep.harmony`，使用 Stage 模型。编译配置为 HarmonyOS SDK 26.0.1，兼容 API 14 及以上。

## 运行

1. 在项目根目录执行 `python3 service/server.py --host 0.0.0.0 --port 8787` 启动开发服务。
2. 用 DevEco Studio 打开 `TogetherKeepHarmony`，选择已配置的模拟器或已签名的测试设备，运行 entry 模块。
3. 在登录页填写设备能访问的服务地址，例如同一局域网电脑的 `http://192.168.1.23:8787`。设备的 `127.0.0.1` 指向设备自身。注册账号，或者使用其他端已有的账号登录。密码至少 6 个字符。

在 macOS 上可用 DevEco Studio 自带命令行构建调试 HAP。

```sh
deveco='/Applications/DevEco-Studio.app/Contents'
export DEVECO_SDK_HOME="$deveco/sdk"
export JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$deveco/tools/ohpm/bin:$deveco/tools/hvigor/bin:$PATH"
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

默认产物为 `entry/build/default/outputs/default/entry-default-unsigned.hap`。真机运行需要在 DevEco Studio 中配置项目签名。对外部署服务时可在登录页使用 HTTPS 地址。

## 记录与协作

- 从「新建」创建私人 Todo，在详情页点「添加事项」，输入多行后点「完成」保存一条记录。点圆圈可切换事项完成状态。
- 面板支持全部、个人、协作筛选。默认卡片模式按清单顺序展示前 3 项，可直接点事项行勾选；点标题或「查看全部」打开详情。「列表视图」与「卡片视图」切换后记住选择。
- 创建者在详情页点「邀请协作」或「成员」生成邀请码，长按复制。对方在面板点「加入协作」输入邀请码。创建者可在成员页移除成员。
- 点已有事项时从服务端取得整张 Todo 的编辑锁。其他成员可查看已保存的内容和编辑者，在锁定期间仍可写新增事项草稿。应用前台每 2 秒同步清单，编辑时每 20 秒续约。服务端在停止续期 60 秒后释放锁。
- 编辑器点「取消」舍弃草稿，使用系统返回或「保留草稿并返回」保存到本机。重新进入 Todo 可继续草稿。保存超时后点「完成」可使用原请求 ID 重试；原事项版本改变时会显示最新内容，并要求确认合并。
