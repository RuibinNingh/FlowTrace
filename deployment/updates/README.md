# 发布 FlowTrace 客户端更新

[网页版](https://home.ruibin-ningh.top:18473/) · [当前签名清单](https://home.ruibin-ningh.top:18473/downloads/latest.json) · [首版发布回执](../../AI/logs/2026-12-20_client-updates.md) · [Linux 手册](../linux/README.md#正式版本发布)

## 第一次使用

从 0.1.4+5 开始，Windows 和 Android 在启动或回到前台时检查更新，也可在「设置 → 关于流迹 → 检查更新」手动检查。点「稍后再说」后，本次运行仍可在设置里重新打开。升级前先结束同步和导入，处理未保存的输入。个人账本保存在原来的数据位置，自建服务器设置不变。

- **Windows x64**。首选[安装程序](https://home.ruibin-ningh.top:18473/downloads/0.6.0-13/FlowTrace-0.6.0-13-windows-x64-setup.exe)，双击即可安装或升级，旧版一直更新失败时也用它。需要免安装时，先正常退出旧版，再完整解压 [ZIP](https://home.ruibin-ningh.top:18473/downloads/0.6.0-13/FlowTrace-0.6.0-13-windows-x64.zip) 到能写入的独立文件夹，打开 `FlowTrace/flowtrace.exe`。保留清单和助手。不要把个人文件放进程序目录。以后确认更新后会自动下载、校验、替换并重启。旧程序留在旁边 `FlowTrace-update-*/previous`。该 Alpha 版没有 Authenticode 签名。
- **Android**。旧版使用 [APK](https://home.ruibin-ningh.top:18473/downloads/0.6.0-13/FlowTrace-0.6.0-13-android.apk) 覆盖安装，保留原应用和数据。以后选择「下载并安装」，首次按系统提示允许流迹作为安装来源，在系统安装器确认更新。可以取消。沿用 `com.flowtrace.flowtrace.dev` 和原 Alpha 调试证书。
- **Web**。已有页面保存好工作后点「更新」，所有流迹窗口保存完成后一起刷新。无法切换时先结束正在进行的操作，再重试或关闭所有流迹标签重开。保留站点存储。

## 发布电脑

从仓库根目录使用 PowerShell。准备 Windows x64、Git、OpenSSH、Flutter、Visual Studio C++ 与可再分发运行库、.NET Framework 4.x 编译器、Android SDK 和已有 Alpha 签名环境。构建用 `pubspec.lock`。Python 3.11+ 需要 `cryptography>=41`、`pywin32`，运行测试还需 `pytest`。主机系统 Python 需要 `cryptography` 和 `hashlib.file_digest`。SSH 仅用已验证的主机记录和已有免交互授权。

内置公钥为 `apps/flowtrace/assets/updates/ed25519.pub`。对应私钥由当前发布电脑的 Windows 用户用 DPAPI 保护，位于 `%LOCALAPPDATA%\FlowTraceRelease\updates-v1.dpapi`。`signing.py` 的初始化仅用于建立全新身份，本项目已有身份，日常不要运行初始化。私钥、Android 签名材料和 SSH 凭据均留在发布环境。迁机前先验证同一签名身份的受控恢复能力。单独复制 DPAPI 文件不能保证可在另一用户或机器解密。丢失旧身份时停止签发，重新分发可信首装包并明确迁移路径。

## 每个正式版本

先按[兼容和部署要求](../linux/README.md#正式版本发布)核对生产后端。`release.py` 只部署客户端静态文件。需要新接口或数据库迁移时，应先完成相应服务端的独立发布及兼容验收。确认窗口和目标提交，把 `apps/flowtrace/pubspec.yaml` 中版本提高，构建号严格递增，三段版本不倒退。提交后执行下列命令，`$revision` 指向要发布的本地提交。示例的版本号和说明需换成实际发行内容。

```powershell
$env:PYTHONUTF8 = '1'
$revision = git rev-parse --verify HEAD
$notes = '本次更新的用户可见变化'
python deployment/updates/release.py build --ref $revision --notes $notes
$folder = 'outputs/releases/FlowTrace-0.6.0+13'
python deployment/updates/release.py check --folder $folder
```

`build` 只读取目标提交的客户端和 Windows 打包脚本，在 `work/ft-*` 隔离构建。校验本机签名身份、依赖锁、Android 包名/证书/版本/三个 ABI、Windows 逐文件清单以及 Web 资源，签发 `latest.json`，输出到全新目录。`check` 校验冻结包，不访问生产。验收后发布同一目录并复核。

```powershell
python deployment/updates/release.py publish --folder $folder
python deployment/updates/release.py verify --folder $folder
node tests/e2e/web/check_published_update.cjs $folder
```

对于已经验收的源码，也可用一条命令完成构建、签名、上传、切换和 HTTPS 复核。

```powershell
python deployment/updates/release.py publish --ref $revision --notes $notes
```

`publish` 是推送正式客户端版本的入口。日常 Git 提交和推送不会改动生产。已有冻结目录时使用 `--folder`，不在原位置重建。只有 `publish` 会上传和切换。`verify` 和浏览器检查仅访问公开入口，浏览器依赖见 [Web 验收](../../tests/e2e/web/README.md)。

## 切换与恢复

1. 本机拒绝同构建号和降版。只上传三份包、Windows 安装程序、签名清单及三个核验和部署脚本到主机项目目录 `updates/<发行标识>/`。校验服务器主机身份。安装端独占 `/run/lock/flowtrace-release.lock`，再验签名、包内容、上传前后的交付清单、现行网页和后端指针、服务状态、实际数据库迁移版本、当前更新清单。
2. 备份交付清单、旧 Web 路径和已有更新清单。调用 `flowtrace-backup.service` 并核对本轮 InvocationID 的唯一已验证备份。准备新版本独立下载目录和 Web 目录。`www` 可读，公开目录不含私钥、脚本或业务资料。
3. 原子切换 Web。校验正式 HTTPS 首页、完整资源、版本清单、两个安装包、API 就绪和服务基线，最后原子替换 `/downloads/latest.json`。同一签名文件也位于 `/downloads/<版本-构建号>/latest.json`。保留原后端和历史验收字段，更新 `delivery-manifest.json`，另写 `production-update.json` 和 `production-receipt.json`。本机再次通过 HTTPS 核对。服务器经路由器访问自己的公网名字时偶尔会中途断开，复核会重新下载，最多五次；内容摘要不符仍立即判为失败。
4. 切换过程验证失败时脚本尝试恢复本次变更过的 Web 和更新清单。若 SSH 中断、回执写入失败或本机最后一次核对失败，先查真实指针、签名清单、交付清单及回执，避免重复发布。已成功发布后的人工回退须持同一锁并确认未被接续发行替换。从回执指向的备份恢复旧 Web 链接、原更新清单和对应客户端字段，保留后来独立发布的后端字段，重新核验。首版此前没有更新清单，回退时只撤下匹配本次摘要的入口。不要降级已安装客户端、覆盖数据库或删除仍供请求使用的版本目录。需要修复已安装程序时，发布更高构建号。

本地回归命令为 `python -m pytest -q deployment/updates tests/e2e/windows/test_update_rollback.py`。客户端、升级和多窗口验证见[更新模块](../../AI/modules/client-updates.md)。
