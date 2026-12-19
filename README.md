# TogetherKeep

TogetherKeep 是 Android、iOS 和 HarmonyOS 共用数据的协作 Todo 应用。一个 Todo 包含多条可换行的事项，支持卡片或列表浏览、直接勾选、邀请协作和整张 Todo 的独占编辑。

## 产品与设计

- [产品需求与验收场景](docs/PRD.md)
- [三端界面与交互设计](docs/DESIGN.md)
- [三端 UI 自动化验收方案与会话交接](docs/UI_AUTOMATION.md)
- [可交互设计稿（三端通用）](design/todo-ui-design.html)
- [客户端与服务架构](docs/ARCHITECTURE.md)
- [三端内测构建、上传与下载安装](docs/INTERNAL_DISTRIBUTION.md)

## 仓库目录与验证

| 目录 | 职责与改动入口 | 验证 |
| --- | --- | --- |
| `TogetherKeepAndroid/` | Android 应用，功能代码在 `app/src/main` | 在本目录用 JDK 25、Android SDK 37 执行 `./gradlew :app:assembleDebug`，见 [Android 说明](TogetherKeepAndroid/README.md) |
| `TogetherKeepiOS/` | iOS 应用，`Sources/` 为功能代码，`Tests/` 为 Swift 模型测试 | 在 macOS 编译模型测试和无签名模拟器版本，见 [iOS 说明](TogetherKeepiOS/README.md)和 [CI 命令](.github/workflows/backend-tests.yml) |
| `TogetherKeepHarmony/` | HarmonyOS 应用，`entry/` 为客户端模块 | 用 DevEco / HarmonyOS SDK 26.0.1 执行 [HAP 构建](TogetherKeepHarmony/README.md) |
| `service/` | Python HTTP 服务和 SQLite 持久化 | 从仓库根目录运行 `python3 -m unittest discover -s tests -p 'test_collaboration.py' -v`，见 [服务说明](service/README.md) |
| `contracts/` | 三端共享的 HTTP 契约入口、样例和兼容性约定 | 从 [共享契约](contracts/README.md)定位服务响应和客户端解码测试 |
| `bin/`、`templates/` | 独立示例生成器和模板 | 从仓库根目录运行 `python3 -m unittest discover -s tests -p 'test_generator.py' -v` |
| `tests/` | Python 协作服务和生成器回归测试 | `python3 -m unittest discover -s tests -v` |
| `docs/`、`design/` | 产品与架构文档、交互设计稿 | 按产品场景查看受影响的文档和设计稿 |
| `.github/` | GitHub Actions 工作流、影响规则与测试 | `python3 -m unittest discover -s .github/ci -v`，用 `actionlint` 校验工作流 |

三端各自通过数据层消费服务的 HTTP JSON API。各端源码、服务实现和独立的生成器分别维护，应用之间没有源码依赖。调整服务字段或语义时，从 [共享契约](contracts/README.md)核对消费者，再更新服务与受影响客户端的验证。调整某端 UI 或本地存储时，从该端的工程说明入手。

### 按改动影响运行的 CI

PR、`main` 推送和合并队列事件都会提交同一个 **Repository CI** 检查结果。PR 比较 GitHub 合并提交与它的第一父提交，推送比较事件推送前后的两棵树，合并队列比较队列基线和队列提交。重命名按旧路径删除、新路径新增处理。基线不可用、改动无法归类、修改根目录公共配置或 `.github/` 时选择所有检查。

| 改动 | 选择的检查 |
| --- | --- |
| 仅一个客户端目录的应用或工程文件 | 对应客户端 |
| 服务实现或共享契约 | 三个客户端和完整 Python 回归测试 |
| Python 回归测试目录 | 服务和生成器 |
| 生成器或模板 | 生成器 |
| README、各端顶层 README / ARCHITECTURE、服务 README、`docs/`、`design/` | 只运行分派及汇总，平台和 Python 业务检查均跳过 |

检查汇总列出执行结果和跳过原因。Android 编译调试 APK，iOS 在 macOS 运行 Swift 测试并编译模拟器版本，两者都无需启动设备。GitHub 托管环境没有项目所需的 DevEco / HarmonyOS 26.0.1 SDK，命中 HarmonyOS 时汇总和日志会显示「未运行」。该状态不计为 HAP 构建通过。如需核验 HAP，请用上述本地构建入口或由负责人授权隔离且具备相应 SDK 的 runner。公共 PR 在 GitHub 托管 runner 上使用只读仓库权限，不挂载签名或部署凭据，也不在项目的自托管机上执行。

## 运行应用

三端登录页默认使用 `https://service-dprkqbfy.sealosbja.site`，也可填写自建服务地址。本地联调时，在仓库根目录运行 `python3 service/server.py`，再按设备设置登录页地址。详见[协作服务说明](service/README.md)。

用第一个账号创建 Todo，在「邀请协作」中生成并出示二维码。另一个账号在面板打开加入协作入口，点「扫描邀请二维码」，识别后点「查看邀请」核对范围，再点「仅加入这张清单」。也可以手动输入二维码下方的邀请码。两个账号需连接同一个服务。

- [Android 工程与构建](TogetherKeepAndroid/README.md)
- [iOS 工程与构建](TogetherKeepiOS/README.md)
- [HarmonyOS 工程与构建](TogetherKeepHarmony/README.md)

### 内测安装包

维护者通过 `Internal beta distribution` 工作流选择 Android、iOS、HarmonyOS 并输入版本号，所选端分别校验、签名并直传私有对象存储。内测人员登录同一服务的 `/beta` 页面获取安装包；每端保留最近 3 个成功产物。该链路不上传应用商店，也不需要测试人员申请审核。

Android 可直接下载 APK；iOS 仅支持 UDID 已加入 Ad Hoc Profile 的设备；HarmonyOS 首版下载 HAP 后通过电脑 `hdc install` 安装。首次配置签名材料、对象存储和真机验收见[内测分发指南](docs/INTERNAL_DISTRIBUTION.md)。

## 创建项目

仓库另外保留了独立项目生成器。生成器创建的是单项待办示例。要运行上述协作应用，打开本仓库内已有的三个工程。生成示例时运行以下命令。

```sh
./bin/create-android FamilyAndroid com.example.family.android --output /tmp/FamilyAndroid
./bin/create-ios FamilyiOS com.example.family.ios --output /tmp/FamilyiOS
./bin/create-harmony FamilyHarmony com.example.family.harmony --output /tmp/FamilyHarmony
```

也可使用 `./bin/create-project android|ios|harmony NAME APPLICATION_ID`。省略 `--output` 时，项目会创建在当前目录下的 `NAME` 文件夹。命令拒绝覆盖已有路径。项目名支持以字母开头的 ASCII 字母和数字，应用 ID 使用小写反向域名。

想从任意目录直接输入 `create-android`、`create-ios` 或 `create-harmony`，可以在模板仓库根目录运行 `export PATH="$PWD/bin:$PATH"`，或把该 `bin` 目录的绝对路径加到 shell 配置。

## 构建生成的工程

### Android

设置 `JAVA_HOME` 指向兼容 JDK，推荐 JDK 21 或 Android Studio 自带 JDK。设置 `ANDROID_HOME` 并安装 Android SDK 37。本模板随工程提供 Gradle Wrapper。

```sh
cd /tmp/FamilyAndroid
./gradlew :app:assembleDebug
```

输出位于 `app/build/outputs/apk/debug/`。也可以用 Android Studio 打开生成的目录。

### iOS

使用 macOS 上的 Xcode 16 或以上版本。命令直接生成带共享 Scheme 的 `.xcodeproj`，部署目标为 iOS 17。构建模拟器版本：

```sh
cd /tmp/FamilyiOS
xcodebuild -project FamilyiOS.xcodeproj -scheme FamilyiOS \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

真机调试时，在 Xcode 中选择开发团队。

### HarmonyOS

使用 DevEco Studio 或 HarmonyOS 命令行工具。模板配置面向 HarmonyOS API 26 的构建工具和 API 14 的最低兼容版本。若使用 DevEco Studio 内置工具，在 macOS 上可以按实际安装路径设置：

```sh
deveco='/Applications/DevEco-Studio.app/Contents'
export DEVECO_SDK_HOME="$deveco/sdk"
export JAVA_HOME="$deveco/jbr/Contents/Home"
export PATH="$deveco/tools/node/bin:$deveco/tools/ohpm/bin:$deveco/tools/hvigor/bin:$PATH"

cd /tmp/FamilyHarmony
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p buildMode=debug --no-daemon
```

调试产物在 `entry/build/default/outputs/default/`。向真机安装时按 DevEco Studio 的签名流程生成已签名的 HAP。

## 扩展功能

每次生成都会在项目根目录写入 `README.md`，包含本端工程入口、构建命令、分层架构和开发规范。开发者和 AI 可以从该文件定位功能并选择验证方式。示例使用 Android SharedPreferences、iOS UserDefaults 和鸿蒙 ArkData Preferences 保存单项任务。加入多任务数据和同步队列时，可在三个项目的数据层分别替换为 Room、SwiftData 和 ArkData 关系型存储，再接入共享 API。

在仓库根目录运行协作服务集成测试和生成器回归测试。

```sh
python3 -m unittest discover -s tests
```
