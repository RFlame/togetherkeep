# 设计稿页面功能对照表

<!-- mobile-ui-visual/v1 -->

由 mobile-ui-visual 根据 visual-pages.json 生成。每个状态使用独立编号。

| 编号 | 页面 | 状态 | 功能 | 入口与前置条件 | 设计稿 | 版本 | 来源 | 关联文件 | 稿件指纹 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| AUTH-LOGIN | 登录 | 空表单 | 用户名、密码、同步服务、登录 | 未登录启动 → 默认登录，键盘收起，不提交 | docs/visual-design/auth/android-login.png | v1.6 · c47e4dccea | design/todo-ui-design.html · authView() / login | design/todo-ui-design.html、docs/DESIGN.md、docs/visual-design/auth/harmony-login.png、docs/visual-design/auth/ios-login.png | ae79e90dfad2 |
| AUTH-REGISTER | 注册 | 空表单 | 用户名、密码至少 6 个字符、同步服务、注册并进入面板 | 未登录启动 → 点击顶部「注册」，键盘收起，不提交 | docs/visual-design/auth/android-register.png | v1.6 · c47e4dccea | design/todo-ui-design.html · authView() / register | design/todo-ui-design.html、docs/DESIGN.md、docs/visual-design/auth/harmony-register.png、docs/visual-design/auth/ios-register.png | 9a27a9e3d127 |
