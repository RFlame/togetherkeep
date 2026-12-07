# TogetherKeep

TogetherKeep 是 Android、iOS 和 HarmonyOS 共用数据的协作 Todo 应用。一个 Todo 包含多条可换行的事项，支持卡片或列表浏览、直接勾选、邀请协作和整张 Todo 的独占编辑。

## 产品与设计

- [产品需求与验收场景](docs/PRD.md)
- [三端界面与交互设计](docs/DESIGN.md)
- [可交互设计稿](design/ios-todo-preview.html)
- [客户端与服务架构](docs/ARCHITECTURE.md)

## 运行应用

三端登录页默认使用 `https://service-dprkqbfy.sealosbja.site`，也可填写自建服务地址。本地联调时，在仓库根目录运行 `python3 service/server.py`，再按设备设置登录页地址。详见[协作服务说明](service/README.md)。

用第一个账号创建 Todo，在「邀请协作」中生成并出示二维码。另一个账号在面板打开加入协作入口，点「扫描邀请二维码」，识别后点「确认加入」。也可以手动输入二维码下方的邀请码。两个账号需连接同一个服务。

- [Android 工程与构建](TogetherKeepAndroid/README.md)
- [iOS 工程与构建](TogetherKeepiOS/README.md)
- [HarmonyOS 工程与构建](TogetherKeepHarmony/README.md)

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
