# TogetherKeep iOS

SwiftUI 原生应用，支持 iOS 17 及以上版本。工程入口是 `TogetherKeepiOS.xcodeproj`，Scheme 为 `TogetherKeepiOS`。

## 运行

在仓库根目录按项目 README 启动共享服务，再从 Xcode 选择 iPhone 模拟器运行。登录页默认连接 `http://127.0.0.1:8787`。真机调试时，把登录页服务地址改成同一局域网内可访问的服务地址，允许应用访问本地网络，并在 Xcode 中选择自己的签名团队。公网服务使用 HTTPS。

在本目录执行以下命令可构建模拟器版本。

```sh
xcodebuild -project TogetherKeepiOS.xcodeproj -scheme TogetherKeepiOS \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## 使用

1. 注册或登录账号，点「新建 Todo」，在详情页点「添加事项」。正文支持换行，点「完成」提交一条事项。
2. 面板默认显示卡片，每张展示前 3 条事项，点圆圈或该行可以勾选。右侧分段控件可切换到列表，应用会记住选择。
3. 创建者在详情页点成员按钮生成邀请码。另一台设备连接相同的服务，用自己的账号登录，从面板左上角账户菜单选择「用邀请码加入」。
4. 编辑已有事项时，其他会话可阅读已保存正文和创建本地草稿。当前编辑者保存或取消后解锁。网络中断时保留本机草稿，恢复后在同一事项点「完成」。版本冲突时，对照最新正文修改草稿、确认合并，再提交。

## 数据与同步

`Sources/Features/Todos/Domain` 定义领域模型及仓库协议。`Data` 负责 HTTP 请求、钥匙串会话和按服务地址、账号隔离的本机草稿及阅读缓存。`Presentation` 包含 SwiftUI 页面和主线程状态模型。前台每约 2 秒读取服务状态，既有事项编辑期间每约 20 秒续租。提交重试沿用原请求 ID。面板和详情展示服务已确认的事项状态。
