# 三端内测分发指南

本流程从同一个 Git 提交构建 Android、iOS 和 HarmonyOS 安装包，直接上传到私有 S3 兼容对象存储，并通过现有服务的 `/beta` 页面分发。它不连接应用商店或第三方内测平台，不设置测试人员申请审核。

## 1. 准备访问控制与对象存储

1. 创建私有 Bucket，禁止公开 ACL。为服务创建仅限 `internal-releases/*` 的读写凭据；不要复用管理员级云账号密钥。建议仅对临时前缀 `internal-releases/uploads/` 设置 2 天过期生命周期，作为离线期间的孤儿清理兜底；不要对整个 `internal-releases/` 设置过期。
2. 在 GitHub 仓库创建受保护 Environment：`internal-distribution`，只允许维护者用于 `main` 分支的内测发布。普通 PR 工作流不会读取这些 Secrets。
3. 生成独立高熵 `BETA_CI_TOKEN`，不要复用用户登录 Token。
4. 在服务部署环境配置下表变量，修改 `BETA_TESTER_IDS` 后重启服务。

| 服务变量 | 配置 |
| --- | --- |
| `BETA_TESTER_IDS` | 内测账号 `users.id`，逗号分隔；账号仍须登录 |
| `BETA_CI_TOKEN` | 与 GitHub Environment 中同名的发布凭据 |
| `BETA_PUBLIC_BASE_URL` | 服务受信任的 HTTPS 外部地址，不带末尾 `/` |
| `BETA_S3_ENDPOINT` | S3 兼容服务 HTTPS Endpoint；AWS 默认 Endpoint 可留空 |
| `BETA_S3_REGION` / `BETA_S3_BUCKET` | 私有 Bucket 区域与名称 |
| `BETA_S3_ACCESS_KEY_ID` / `BETA_S3_SECRET_ACCESS_KEY` | 限定权限的对象存储密钥 |
| `BETA_S3_PREFIX` | 可选，默认 `internal-releases` |

生产镜像需要安装 `service/requirements.txt`，并部署 `server.py`、`beta.py`、`beta_page.html`。现有 `.sealos/Dockerfile.service` 已包含这些步骤。iOS OTA 要求页面、manifest 和 IPA 均为设备信任的 HTTPS，自签证书或 HTTP 不能用于生产安装。对象存储需支持 SigV4 预签名 PUT、S3 `ChecksumSHA256`、`HeadObject ChecksumMode` 和 `CopySourceIfMatch`，上线前应在所选服务商完成真实上传验收。

## 2. 配置 GitHub Secrets

在 `internal-distribution` Environment 配置公共变量：

- `BETA_SERVICE_URL`：与服务的 `BETA_PUBLIC_BASE_URL` 一致。
- `BETA_CI_TOKEN`：独立发布凭据。

签名材料使用 Base64 传入，工作流只解码到 Runner 临时目录，不打印私钥或密码。具体 Secret 名称以 `.github/workflows/internal-release.yml` 为准。

### Android

配置内部 release Keystore、store password、key alias 和 key password，对应 Secrets：`ANDROID_BETA_KEYSTORE_BASE64`、`ANDROID_BETA_KEYSTORE_PASSWORD`、`ANDROID_BETA_KEY_ALIAS`、`ANDROID_BETA_KEY_PASSWORD`。后续版本必须继续使用同一证书，否则不能覆盖安装。工作流执行测试、`assembleRelease` 和 `apksigner verify`，不会上传 Debug 或未签名 APK。

### iOS

准备 Apple Developer Ad Hoc distribution certificate（P12）、对应私钥密码、开发团队 ID 和 Ad Hoc mobileprovision，对应 Secrets：`IOS_ADHOC_CERTIFICATE_P12_BASE64`、`IOS_ADHOC_CERTIFICATE_PASSWORD`、`IOS_ADHOC_PROVISIONING_PROFILE_BASE64`。Profile 必须匹配 `com.togetherkeep.ios` 并包含全部测试设备 UDID。新增设备后，更新 Profile 及 Secret，再重新发布。

工作流在 macOS 临时 Keychain 中导入证书，先跑现有 Swift 测试和模拟器构建，再 archive、导出 Ad Hoc IPA 并检查签名。完整 SemVer 显示在内测页；iOS `MARKETING_VERSION` 使用其数值核心（例如 `1.0.0-beta.1` 对应 `1.0.0`），构建号使用工作流数字。服务在下载页动态生成 `itms-services` 所需 manifest，CI 不上传 App Store 或 TestFlight。

### HarmonyOS

准备调试证书、P12、密钥别名、密码和包含测试设备 UDID 的调试 Profile，对应 Secrets：`HARMONY_BETA_KEYSTORE_BASE64`、`HARMONY_BETA_STORE_PASSWORD`、`HARMONY_BETA_KEY_ALIAS`、`HARMONY_BETA_KEY_PASSWORD`、`HARMONY_BETA_CERT_CHAIN_BASE64`、`HARMONY_BETA_PROFILE_BASE64`。只在隔离的 `[self-hosted, harmony, Windows]` Runner 上配置这些 Secrets；Runner 还需提供 `python3`、Git Bash `base64/cygpath`、现有 `HARMONY_RUNNER_ENABLED=true` 和 DevEco / SDK 26.0.1 环境。

工作流仅在 Runner 工作副本中注入版本与签名配置，构建 release signed HAP。普通调试 HAP 不承诺手机网页直接安装。

## 3. 发布

在 Actions 打开 `internal-release.yml` 对应工作流，以 `main` 为分支手动运行：

- `action = publish`
- `version`：语义化版本，例如 `0.1.0`
- `platforms`：逗号分隔的 `android,ios,harmony`，可只选部分平台

构建号使用工作流 `run_number`，提交使用 `github.sha`。同一运行重复执行保持幂等；失败平台可以重跑，已成功平台不会被覆盖。不同平台互不等待最终结果，单端失败不会阻止其他端开放下载。

上传只接受对应 `.apk`、`.ipa`、`.hap`，单包最大 500 MiB。预签名 PUT 有效期 60 分钟，每次签发使用独立 `uploadId`、临时对象键和按尝试分代的最终对象键，完成通知必须携带同一 `uploadId`。PUT 绑定 S3 `ChecksumSHA256`，由对象存储校验实际内容；服务核对大小和校验和后，以源 ETag 条件复制到从未签发 PUT 的当前代最终对象，再开放下载。旧任务的迟到复制只能写入旧代对象，复制窗口内的重放会使 ETag 条件失败，均不能污染当前版本。安装包不经过 Python API 容器，复制发生在对象存储内部。

## 4. 测试人员安装

打开 `https://你的服务域名/beta`，用内测名单中的 TogetherKeep 账号登录。页面显示每端最新成功产物、最近 3 个成功历史版本及近期失败状态，包含版本、构建号、提交、构建时间和 SHA-256。

- **Android**：点“下载并安装 APK”，允许浏览器“安装未知应用”，再确认系统安装。签名一致时可覆盖升级。
- **iOS**：在已登记 UDID 的设备上点“安装 iOS 应用”。页面签发 10 分钟授权，系统再读取动态 manifest 和 IPA。
- **HarmonyOS**：点“下载 HAP”，将文件传到已开启调试且 UDID 已登记的设备。在电脑执行：

  ```sh
  hdc install TogetherKeep-harmony-版本号.hap
  ```

  也可使用 DevEco Studio 安装。不要把该按钮理解为手机浏览器一键安装。

对象存储下载地址有效期 10 分钟。未登录或非名单账号无法获取地址；已经签发的地址在有效期内可被持有者访问，过期后需回页面重新获取。

## 5. 删除与保留

每端保留最近 3 个成功产物。第 4 个成功产物开放后，最旧记录立即移出下载列表，其他端不受影响。上传超时标记失败，失败记录与残留对象在后续发布维护中于 30 天后清理。最终下载对象随删除清理；上传临时对象会等对应 PUT 地址到期后，在后续列表或发布维护中清除，避免重放留下孤儿对象。下载资格不等待临时对象清理，立即失效。

维护者手动运行同一工作流并选择：

- `action = delete`
- `releaseId`：发布记录 ID
- `deletePlatform`：可选，仅删除指定平台；留空删除该发布的全部平台

删除最新产物后，页面自动将前一个成功产物显示为最新。普通下载页没有管理按钮，维护接口只接受独立 CI 凭据。

## 6. 验证

无真实云凭据的服务回归：

```sh
python3 -m unittest discover -s tests -p 'test_*.py' -v
python3 -m unittest discover -s .github/ci -v
```

发布链路完成后必须执行真实验收：

1. Android 内测账号从 `/beta` 下载并用内部 release 签名包覆盖安装。
2. iOS 在 UDID 已登记的设备上通过页面 OTA 安装；未登记设备应被系统拒绝。
3. HarmonyOS 下载 signed HAP，通过 `hdc install` 安装到已登记设备。
4. 非名单账号无法列表或获取地址；下载地址过期后失效。
5. 连续发布同端第 4 个成功产物后，仅最旧成功产物被清理，其他平台不受影响。
