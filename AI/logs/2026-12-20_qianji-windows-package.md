# 2026-12-20 钱迹修复 Windows x64 打包

> **任务**
> - 标识：qianji-windows-package
> - 状态：已交付

## 背景

用户要求“打包给我 Windows 版本”。在 Windows 本机从 `ec02d67` 导出客户端及 Windows 打包脚本，并纳入[已验收的钱迹核对结果修复](2026-12-20_qianji-preview-rejection.md)。已向并行发布任务说明此次为独立的本地交付。

## 行为变化

钱迹预览完成且整批不能导入时，客户端结束核对并显示问题行与原因。构建沿用应用版本 `0.1.3+4`，以 ZIP 名的 `qianji-fix` 标识修复包。

## 影响文件

独立构建快照叠加 `apps/flowtrace/lib/features/data_tools/` 下的 `import_error_labels.dart`、`stage_import_flow.dart` 和 `stage_import_views.dart`。本轮新增交付包、校验文件及本记录。已核对[客户端模块](../modules/client.md)、[Windows 模块](../modules/windows.md)和[打包说明](../../deployment/windows/README.md)，现有平台位置和打包命令仍适用。

- 产物位于 `outputs/releases/FlowTrace-0.1.3+4-qianji-fix-20261220/`。
- `FlowTrace-0.1.3+4-qianji-fix-windows-x64.zip` 为 30,515,861 字节。SHA-256 为 `99c76b8c1617fa873deece9ec904866d5bf2da74032224278852574d0d6d2572`。

## 已执行验证

- `git archive ec02d67 apps/flowtrace deployment/windows` 生成独立快照。`flutter --no-version-check pub get --enforce-lockfile` 完成且 `pubspec.lock` 摘要一致。
- `flutter --no-version-check build windows --release --no-pub --target lib/main.dart` 首次卡在 SQLite x64 运行库下载。停止本次下载进程，核对本机缓存 DLL 与 `sqlite3` 3.5.2 内置摘要一致，再将 DLL 复制到隔离快照缓存。以同一命令重跑，32.5 秒构建成功。
- `Package-FlowTrace.ps1 -Version '0.1.3+4' -BuildProfile production` 生成 ZIP。`Expand-FlowTrace.ps1` 校验 ZIP 和清单中的 30 个文件，解压后 `app.so` 与新编译产物摘要一致。EXE 的文件版本为 `0.1.3+4`，应用签名状态为 `NotSigned`，所带 Microsoft VC 运行库签名有效。交付文件与已校验 ZIP 摘要一致，原同版本 ZIP 摘要仍为 `39044573924802916597a8a92ea15645661f632591529dd760b658d14a0541b0`。
- 从解压目录以 `--flowtrace-data-dir` 指向全新本地路径启动。SQLite `quick_check` 返回 `ok`，schema 为 5，默认 HTTPS 地址已登记，待同步写入为 0。已关闭本次验证进程。

## 未执行验证

Windows 验收覆盖普通入口启动。完整导入旅程沿用前轮合成账单的 Web 验证，未在 Windows 包内登录或操作真实账本。旧数据升级和干净机器启动未复验。本次为本地交付，未提交、推送或部署。
