# TogetherKeep Android

在 Android Studio 打开本目录。工程使用 Kotlin、Jetpack Compose、Gradle Wrapper、Android SDK 37 和 JDK 25，最低运行版本为 Android 8.0（API 26）。在终端中将 `JAVA_HOME` 指向 JDK 25，将 `ANDROID_HOME` 或 `local.properties` 的 `sdk.dir` 指向 Android SDK。随后构建调试包。

```sh
./gradlew :app:assembleDebug
```

APK 位于 `app/build/outputs/apk/debug/app-debug.apk`。登录页默认使用 `https://service-dprkqbfy.sealosbja.site`。本地联调时，标准 Android 模拟器可填写 `http://10.0.2.2:8787`，真机可填写电脑的局域网地址。Debug 构建支持本机或局域网 HTTP，发布构建使用 HTTPS。Android 17 及以上设备连接局域网地址时，请允许「附近设备」权限。[Android 本地网络权限说明](https://developer.android.com/privacy-and-security/local-network-permission)

各端连接同一个服务后，可以用不同账号协作。

注册或登录后点「新建 Todo」，在详情中添加多行事项。面板默认用双列卡片展示每张清单的前 3 条事项，可用宽度达到 600 dp 时显示三列。点圆圈勾选，点正文或「查看全部」进入详情。切换到单列列表后可左滑清单；详情中可左滑事项。删除仅向有权限的创建者开放，并需二次确认。[查看模拟器截图](../design/assets/android-v1.4/)。

创建者在详情的「成员」页生成邀请码，同时展示邀请二维码。对方在面板打开「账户 → 用邀请码加入」，点「扫描邀请二维码」并允许使用相机。识别后点击「确认加入」接受邀请，也可手动输入邀请码。

也可以在「新建 Todo → 最近协作人」选择邀请对象，或在成员页输入对方的登录用户名。受邀者在「协作邀请」中接受后直接进入详情；拒绝则留在邀请列表。

详情中点已有事项先取得该 Todo 的编辑锁，其他成员可以查看和写新增草稿。前台约每 2 秒刷新，持锁编辑时每 20 秒续期。断网时保留最近清单和当前草稿，重新打开同一事项可找回草稿并对照最新版本。保存超时后点「重试」沿用原提交编号。

`features/todos/domain` 定义领域模型和仓库接口，`data/AndroidTodoRepository.kt` 提供 HTTP、按服务与账号隔离的缓存及草稿、Android Keystore 加密的会话令牌。Compose 页面和前后台同步由 `presentation` 和 `MainActivity` 连接。
