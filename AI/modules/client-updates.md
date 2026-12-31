# 客户端更新

> - 职责：从主服务器分发同一版本的 Windows、Android、Web，发现新版、提示、验证文件、保护草稿并交接安装。
> - 入口：`deployment/updates/release.py`、`apps/flowtrace/lib/features/updates/`、`lib/platform/updates/`、`lib/platform/web/`、`deployment/windows/FlowTrace.Update.cs`、`FlowTrace.Setup.cs`、Android `UpdateBridge.kt`。
> - 不变量：原生更新源固定，匿名请求，公钥验签和整包核验成功后才安装。仅允许更高构建号且版本不倒退。切换前排空写入，保留程序外的用户资料。
> - 必跑测试：`flutter test --no-pub test/updates test/data/update_preparation_test.dart test/windows`、`python -m pytest -q deployment/updates tests/e2e/windows/test_update_rollback.py tests/e2e/windows/test_low_integrity.py tests/e2e/windows/test_setup.py`、真实 Chrome 及隔离原生升级、正式发布后的 HTTPS 核验。
> - 相关：[发布与回退](../../deployment/updates/README.md)、[客户端](client.md)、[Web](web.md)、[Windows](windows.md)、[生产](production-deployment.md)、[首版验收](../logs/2026-12-20_client-updates.md)。

## 检查与交互

正式三端 `0.5.0+11`、Windows 安装程序与现行签名清单已于 2026-12-27 发布，见[本次回执](../logs/2026-12-27_people-release.md)。历史 `0.1.4+5`、`0.1.5+6`、`0.2.0+7`、`0.2.1+8`、`0.3.0+9`、`0.4.0+10` 下载继续可用。

Windows、Android 的普通 Release 从 0.1.4+5 开始支持，旧版需要先手动安装一次。开发构建和本机测试配置不启用原生更新。启动、回到前台和每四小时触发检查，间隔至少一小时。每次自动同步成功后也检查，间隔至少一分钟，更新服务器不可用时改为十分钟。使用中发现的新版等首页空闲时再提示。Web 由页面壳 `checkAfterSync` 执行同样的一分钟限制。仅在首页空闲、应用已解锁且未切换资料空间时自动弹出。自动检查失败不打扰使用。设置页手动检查显示当前版本、检查结果或重试反馈。

用户看到版本、更新说明、下载大小，可推迟、取消下载或重试。安装前调用 `AppController.prepareForUpdate`，保存已登记编辑器的草稿、等待写入结束。未保存的服务器地址、未登记编辑器、导入或同步忙碌、保护状态和导航变化均可能阻止切换。取消或安装失败后恢复写入。没有改动同步协议、账号和金融记录。

## 文件与信任

- 固定 `https://home.ruibin-ningh.top:18473/downloads/latest.json`，不随自建账本地址切换。一次性 HTTP 客户端不附带账号或设备凭据，不跟随重定向。
- UTF-8 外层对象为 `payload` 字符串和 Base64 `signature`。对字符串的原始 UTF-8 字节做 Ed25519 验签，内置公钥见 `assets/updates/ed25519.pub`。签名内容包括 schema 1、产品 FlowTrace、版本、说明、来源提交、Web release ID 和三份产物的字节数与 SHA-256。
- 原生端按版本自行生成路径。例如 `0.1.4+5` 对应 `/downloads/0.1.4-5/FlowTrace-0.1.4-5-windows-x64.zip` 和同目录 `FlowTrace-0.1.4-5-android.apk`。清单最多 16 KiB，每个包最多 512 MiB。下载临时文件只有校验成功才可使用。发布私钥不进入应用、Git、服务器或公共目录。
- Windows 用当前程序内的独立助手检查新旧清单、文件路径、版本和摘要。父进程授权并正常退出后才换目录、重启。Android 在私有缓存复验文件、包名、版本号和安装证书，由系统安装器确认安装。Web 继续信任正式 HTTPS 下的 Service Worker，在独立缓存验证整个发行的资源，所有窗口完成准备后才切换。

- Windows 下载前由原生层 `prepareUpdateDirectory` 检查更新目录的完整性标签。部分桌面会让子目录继承低完整性，助手因此看不到父进程。偏低时只把新建的更新目录改为正常级别，改不了就停止并提示使用安装程序。
- Windows 安装程序内含同一份 ZIP，装到 `%LOCALAPPDATA%\Programs\FlowTrace`，之后照常自动更新。签名清单中对应可选项 `windows_setup`，客户端忽略它。以上自 0.2.1+8 起提供，0.1.4 至 0.2.0 在低完整性目录里不能自动更新，需运行一次安装程序，见[记录](../logs/2026-12-25_windows-low-integrity-update.md)。

## 发布与恢复

正式发布通过 `python deployment/updates/release.py publish` 上传并验收，参数和回退次序见[手册](../../deployment/updates/README.md)。只更新客户端时保留实际后端、数据库和后台回执。生产状态以主机交付清单、独立回执和公开 HTTPS 实取为准。历史下载 URL 保留。签名身份恢复、设备和外网限制见[工作区缺口](workspace.md#当前缺口)。

## 2026-12-31 本轮版本准备
本轮将客户端版本从 `0.5.0+11` 提升到 `0.5.1+12`。发布入口仍为 `deployment/updates/release.py publish`，发布前需完成 Flutter 定向验证和提交，发布后需核对 `latest.json`、Web 资源、Windows 安装包、Android APK 及正式 HTTPS 服务就绪状态。
