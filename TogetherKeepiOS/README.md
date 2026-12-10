# TogetherKeep iOS

SwiftUI 原生应用，支持 iOS 17 及以上版本。工程入口是 `TogetherKeepiOS.xcodeproj`，Scheme 为 `TogetherKeepiOS`。

## 运行

从 Xcode 选择 iPhone 模拟器运行。登录页默认使用 `https://service-dprkqbfy.sealosbja.site`。本地联调时，模拟器可填写 `http://127.0.0.1:8787`，真机可填写电脑的局域网地址，并允许应用访问本地网络。真机调试需在 Xcode 中选择自己的签名团队。

在本目录执行以下命令可构建模拟器版本。

```sh
xcodebuild -project TogetherKeepiOS.xcodeproj -scheme TogetherKeepiOS \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## 使用

1. 注册或登录账号，点「新建 Todo」，在详情页点「添加事项」。正文支持换行，点「完成」提交一条事项。
2. 面板默认显示卡片，每张展示前 3 条事项。点圆圈勾选，点正文进入详情；在详情点标题可编辑标题。右侧分段控件可切换到列表，应用会记住选择。
3. 创建者在详情页点成员按钮生成邀请码，并向对方展示二维码。另一台设备连接同一服务、登录自己的账号后，在面板左上角账户菜单点「用邀请码加入」→「扫描邀请二维码」。扫码后核对邀请码，点「确认加入」。也可以直接粘贴或手动输入邀请码。
4. 创建时可选最近协作人，也可在成员页按登录用户名发送定向邀请。对方在「协作邀请」接受后直接进入详情，拒绝后仍留在邀请列表。
5. 编辑已有事项时，其他会话可阅读已保存正文和创建本地草稿。当前编辑者保存或取消后解锁。网络中断时保留本机草稿，恢复后在同一事项点「完成」。版本冲突时，对照最新版和本地草稿，可保留最新版、返回编辑或保存自己的草稿。

## 数据与同步

`Sources/Features/Todos/Domain` 定义领域模型及仓库协议。`Data` 负责 HTTP 请求、钥匙串会话和按服务地址、账号隔离的本机草稿及阅读缓存。`Presentation` 包含 SwiftUI 页面和主线程状态模型。前台每约 2 秒读取服务状态，既有事项编辑期间每约 20 秒续租。提交重试沿用原请求 ID。面板和详情展示服务已确认的事项状态。
