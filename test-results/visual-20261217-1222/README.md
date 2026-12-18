# 相互记双端视觉验收 · 2026-12-17

[离线矩阵](report.html) · [评分输入](pages.json) · [文件校验值](SHA256SUMS.txt) · [标注抽查](proof.png)

工作区为 dev 分支 a77bb94，含本地包名和主稿变更。采用项目当前工作区执行调试构建，使用已核对的增量构建产物。截图时间按北京时间记录。测试限定本机模拟器。

| 项目 | Android | HarmonyOS |
| --- | --- | --- |
| 模拟器 | Medium Phone API 37，Android 17 | Mate 90 Pro，7.0.0.130，镜像目录 HarmonyOS 7.0.1 |
| 已卸载 | com.togetherkeep.android | com.togetherkeep.harmony |
| 已安装 | com.togetherkeep.android 1.0 (1) | com.togetherkeep.hm 1.0.0 (1000000) |
| 构建 | Gradle :app:assembleDebug | Hvigor assembleHap，default 调试无签名 HAP |
| 安装验证 | ADB 卸载与安装均成功，.app.MainActivity 在前台 | HDC 卸载与安装均成功，EntryAbility 在前台 |
| 最终状态 | [登录页](a-final.png) | [登录页](h-final.png) |
| 已评 / 通过 / 未通过 | 33 / 22 / 11 | 32 / 21 / 11 |

## 范围与复测

- 用本机独立临时库和项目服务，通过 ADB reverse 和 HDC rport 访问回环地址。每端使用独立空账号。账号、清单、成员、锁、归档、邀请由本地测试服务准备，客户端经正常界面登录、切换页面与取证。六项正文沿用 ITEM-001。未执行完整功能用例、故障冲突、操作记录专项及真机光学识别。
- 浅色竖屏，未调整系统语言、密度、主题或字号。Android 使用 wm 与窗口 Insets，鸿蒙依据模拟器配置和 WindowManagerService。以 360 宽预览定位后换算原图逻辑坐标。主稿匹配同端内容区和测试样本，按实际分辨率导出后只裁去浏览器在边缘多渲染的像素。主稿的英文应用名和带图标视图切换按项目规范豁免。
- 普通截图前等待约 0.64 秒，页面切换或同步时追加等待，单个设备命令限时 18 秒。以截图与按需读取的控件树复核，未测量首次稳定时延。共同均分只计 32 个画面。单画面通过须至少 90 分且无关键项。
- 鸿蒙的卡片与列表分别经 uitest 长按，另对卡片用 uinput 验证。模拟器从[面板](h-before.png)进入了[详情](h-lastmenu.png)，[列表长按结果](h-trylist.png)也未显示菜单。只记录本机现象，需复核手势。两端列表左滑均可显示删除确认，本轮选择取消。
- 仅 Android 模拟器为访问隔离服务允许了应用请求的附近设备权限，虚拟相机仅本次允许。测试后已撤销两端转发，停止本轮服务，删除临时数据库。两端再次卸载测试实例、安装相同包，核对空账号、空密码及默认服务地址。保留两台模拟器运行。没有修改客户端、设计或项目基线。

