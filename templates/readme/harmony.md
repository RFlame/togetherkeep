## HarmonyOS 工程入口与构建

使用 ArkTS、ArkUI V2 和 Stage 模型。配置使用 HarmonyOS SDK API 26，最低兼容 API 14。安装 DevEco Studio 或对应的 HarmonyOS 命令行工具，再运行下面的命令。若已配置工具链，可从 `ohpm install --all` 开始。

```sh
deveco='/Applications/DevEco-Studio.app/Contents'
export DEVECO_SDK_HOME="$deveco/sdk"
export JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$deveco/tools/ohpm/bin:$deveco/tools/hvigor/bin:$PATH"

ohpm install --all
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

HAP 位于 `entry/build/default/outputs/default/`。首次引导可能需要下载构建依赖，真机安装需要已签名的 HAP。

| 路径 | 用途 |
| --- | --- |
| `AppScope/app.json5` | 应用标识和版本 |
| `entry/src/main/ets/entryability/EntryAbility.ets` | 应用入口和窗口生命周期 |
| `entry/src/main/ets/pages/Index.ets` | 根页面和依赖注入 |
| `entry/src/main/ets/features/todos/presentation/` | ArkUI 页面和页面模型 |
| `entry/src/main/ets/features/todos/domain/` | 任务模型和仓库接口 |
| `entry/src/main/ets/features/todos/data/` | ArkData Preferences 实现 |

ArkUI V2 页面模型用 `@ObservedV2` 和 `@Trace` 发布状态。页面负责自身订阅的清理，应用或会话入口负责同步生命周期。扩展到多任务和离线队列时，可使用 ArkData 关系型数据库。
