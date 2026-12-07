## iOS 工程入口与构建

使用 SwiftUI、Observation 和 Xcode 16 或以上版本。部署目标为 iOS 17。用下面的命令构建模拟器版本。真机调试时，在 Xcode 中选择开发团队。

```sh
xcodebuild -project __PROJECT_NAME__.xcodeproj -scheme __PROJECT_NAME__ \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

| 路径 | 用途 |
| --- | --- |
| `__PROJECT_NAME__.xcodeproj/` | 应用 target 和共享 Scheme |
| `Sources/App/TogetherApp.swift` | 启动和注入 |
| `Sources/Features/Todos/Presentation/` | SwiftUI 页面和页面模型 |
| `Sources/Features/Todos/Domain/` | 任务模型和仓库接口 |
| `Sources/Features/Todos/Data/` | UserDefaults 实现 |

页面模型用 `@Observable` 发布状态，并用 `@MainActor` 管理界面更新。扩展到多任务和离线队列时，可在数据层接入 SwiftData。持久化对象与领域值类型分别由数据层和领域层维护。
