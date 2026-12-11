# 应用名称与图标

相互记 / TogetherKeep 的应用名称与图标源文件、导出脚本和产物都在这个目录。

## 文件

| 文件 | 作用 |
| --- | --- |
| `artwork.svg` | 主方案图形（透明底，1024 画布）。唯一的源图形，三端资产都由它导出。 |
| `artwork-alt.svg` | 备选图形，只用于预览对比，尚未导出平台资产。 |
| `lib.mjs` | 几何与渲染公共函数：同一份图形既能渲染成 SVG，也能渲染成 Android 的 VectorDrawable。 |
| `export-icons.mjs` | 导出三端资产到 `out/`。 |
| `preview.mjs` | 生成三端桌面效果预览图 `../assets/icon-preview.png`。 |
| `out/` | 导出产物，落地时拷进各端工程。 |

## 重新导出

```sh
cd design/icon
npm install
node export-icons.mjs          # 产出 out/
node preview.mjs               # 产出 ../assets/icon-preview.png
```

`node export-icons.mjs <artwork.svg> <输出目录>` 可以换源图形或输出目录。

## 图形规范

源图形只允许三种元素，都写成单行自闭合标签，导出脚本按固定规则解析：

- `<rect x y width height rx fill [fill-opacity]>`
- `<circle cx cy r fill>`
- `<path d="M x y L x y ..." fill="none" stroke stroke-width>`（只支持 M/L 折线）

颜色只用三个语义色，导出时按变体替换：

| 语义 | 源颜色 | 浅色 | iOS 深色 |
| --- | --- | --- | --- |
| deep（品牌深金） | `#765014` | `#765014` | `#765014` |
| ink（深墨） | `#26231d` | `#26231d` | `#f5cc77` |
| paper（纸白） | `#fffdf8` | `#fffdf8` | `#1e1d1a` |

底色 `#eed397`，iOS 深色版按 Apple 要求给透明底。

## 三端资产

| 平台 | 产物 | 说明 |
| --- | --- | --- |
| iOS | `out/ios/AppIcon.appiconset/` | 单尺寸 1024 + Any / Dark（透明底）/ Tinted（灰度不透明），Xcode 自动生成小尺寸。 |
| Android | `out/android/` | 自适应图标前景 / 背景 / 单色三层，`ic_launcher.xml` 与 `ic_launcher_round.xml` 共用同一组图层。 |
| HarmonyOS | `out/harmony/` | 1024 分层图标（前景透明 PNG、背景纯色不透明 PNG）；启动窗图标按密度分 6 档。 |

Android 的前景和单色层会按 66dp 安全区圆缩放（当前主方案是 0.87）：圆形遮罩下，超出这个圆的图形会被桌面裁掉。iOS 和 HarmonyOS 用原始尺寸。

HarmonyOS 启动窗图标按密度分档，是因为简易启动页的 `startWindowIcon` 按实际像素显示、不随窗口缩放。

## 落地位置（已执行）

### 显示名

跟随系统语言：中文系统显示「相互记」，其他语言显示 TogetherKeep。默认资源放英文，中文放限定目录。

| 平台 | 现状 | 改成 |
| --- | --- | --- |
| Android | `app/src/main/AndroidManifest.xml` 里硬编码 `android:label="TogetherKeep"` | 改成 `@string/app_name`；新建 `res/values/strings.xml`（TogetherKeep）与 `res/values-zh-rCN/strings.xml`（相互记） |
| iOS | 没有任何显示名配置，实际显示 `TogetherKeepiOS` | `Info.plist` 加 `CFBundleDisplayName` = TogetherKeep；新增 `zh-Hans.lproj/InfoPlist.strings`（相互记）和 `en.lproj/InfoPlist.strings`（TogetherKeep）；`knownRegions` 加 `zh-Hans` |
| HarmonyOS | `AppScope/resources/base/element/string.json` 里 `app_name` = TogetherKeepHarmony | base 改成 TogetherKeep；新增 `zh_CN`（相互记）与 `en_US`（TogetherKeep）限定目录 |

包名、目录名、`PRODUCT_NAME`、scheme 名、邀请二维码 `togetherkeep://invite/`、服务端标识都不改名。

### 界面品牌词

中文界面里的品牌词统一改成「相互记」，共 11 处：

- iOS：`Sources/Features/Todos/Presentation/TodoListScreen.swift:587`、`:734`；`Sources/Features/Todos/Presentation/InviteScanner.swift:27`、`:60`；`Info.plist:8`
- Android：`app/src/main/java/com/togetherkeep/android/features/todos/presentation/TodoListScreen.kt:178`、`:189`；`.../InviteQr.kt:74`、`:83`
- HarmonyOS：`entry/src/main/ets/features/todos/presentation/TodoListScreen.ets:241`、`:192`

### 图标接入

| 平台 | 落地位置 |
| --- | --- |
| Android | `app/src/main/res/drawable/ic_launcher_{foreground,background,monochrome}.xml`、`app/src/main/res/mipmap-anydpi-v26/ic_launcher{,_round}.xml`；`AndroidManifest.xml` 补 `android:icon` 与 `android:roundIcon` |
| iOS | `Sources/Assets.xcassets/AppIcon.appiconset/`（工程用 Xcode 16 同步文件夹，放在 `Sources/` 下会自动进 target）；`project.pbxproj` 补 `ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon` |
| HarmonyOS | `AppScope/resources/base/media/` 放前景、背景与分层 json；`app.json5` 与 `module.json5` 的 `icon` 都指向 `$media:app_layered_image`；`entry/src/main/resources/<密度>/media/icon_startwindow.png` 配 `startWindowIcon`，`base/media/` 里另有一份最大档兜底 |

原来的 `AppScope/resources/base/media/app_icon.svg`（蓝色对勾占位图）已删除，三处引用都换成了新图标。

## 待验证

- iOS 的同步文件夹能否自动把 `Assets.xcassets` 和 `.lproj` 纳入 target：**已验证**，`xcodebuild` 构建成功，产物里有 `Assets.car`、`en.lproj` 与 `zh-Hans.lproj`，模拟器主屏显示新图标与「相互记」。
- HarmonyOS 启动窗图标的 6 档密度尺寸（36 / 48 / 72 / 96 / 144 / 216）按 DevEco 惯例推断，落地时用 DevEco 的 Image Asset 核对；密度限定目录没被识别时由 `base/media` 兜底。
- HarmonyOS 的 `AppScope` 下能否用 `zh_CN` / `en_US` 限定目录做应用名多语言，本机没有 DevEco 无法构建验证。
