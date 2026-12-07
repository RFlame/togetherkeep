## Android 工程入口与构建

使用 Kotlin、Jetpack Compose 和 Gradle Wrapper。设置 `JAVA_HOME` 和 `ANDROID_HOME`，安装 Android SDK 37。可使用 Android Studio 自带 JDK，或配置 JDK 21。最低运行版本为 API 26。

```sh
./gradlew :app:assembleDebug
```

调试 APK 位于 `app/build/outputs/apk/debug/`。新增 JVM 测试时放在 `app/src/test/`，并使用 `./gradlew :app:testDebugUnitTest` 验证。

| 路径 | 用途 |
| --- | --- |
| `app/src/main/java/__PACKAGE_PATH__/app/MainActivity.kt` | 启动和注入 |
| `app/src/main/java/__PACKAGE_PATH__/features/todos/presentation/` | Compose 页面和 ViewModel |
| `app/src/main/java/__PACKAGE_PATH__/features/todos/domain/` | 任务模型和仓库接口 |
| `app/src/main/java/__PACKAGE_PATH__/features/todos/data/` | SharedPreferences 实现 |
| `app/build.gradle.kts` | 模块、应用 ID 和 SDK 配置 |

Compose 用 `collectAsStateWithLifecycle()` 订阅 ViewModel 的 `StateFlow`。阻塞式存储写入由数据层在 I/O 调度器上执行。扩展到多任务和离线队列时，可替换为 Room。
