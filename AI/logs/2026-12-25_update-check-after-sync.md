# 2026-12-25 同步后检查更新与 0.2.1+8 构建

> **任务**
> - 标识：update-check-after-sync
> - 状态：已交付

## 背景

用户要求“每次同步的时候正好可以完成的”更新检测，并计划升级后构建新的 Windows 包。此前只在启动、回到前台和每四小时检查，且至少间隔一小时，持续打开的窗口最久约四小时才发现新版。同步在联网时至少每 60 秒运行一次。接续[低完整性目录修复](2026-12-25_windows-low-integrity-update.md)。

## 行为变化

- Windows、Android 每次自动同步成功后检查更新，间隔至少一分钟；上次检查失败时改为十分钟。同步协议和时机不变，检查失败不影响同步。
- 发现新版时若不在空闲首页，等回到首页再提示。点过「稍后再说」的版本在本次运行中不再自动弹出。
- Web 同步后同样检查，间隔至少一分钟。
- 客户端版本提升到 `0.2.1+8`。

## 影响文件

- `apps/flowtrace/lib/features/updates/update_prompt.dart`、`lib/app/flowtrace_app.dart`、`lib/platform/web/`、`web/flowtrace_shell.js`。
- `apps/flowtrace/test/updates/update_prompt_test.dart`、`tests/e2e/web/shell_acceptance.cjs`。
- `apps/flowtrace/pubspec.yaml`、客户端更新与 Web 模块。

## 已执行验证

- `flutter test --no-pub test/updates test/app test/windows test/data/update_preparation_test.dart` 34 项通过，范围分析无问题。
- `node tests/e2e/web/shell_acceptance.cjs --headless` 在真实 Chrome 中 15 项通过，含新增的一分钟限制。Web 封装测试 11 项通过。
- 提升版本后完整 `flutter test --no-pub` 1145 项通过，8 项默认跳过。完整分析只有 6 条既有风格提示。
- 从 `a9f6807` 隔离构建并签名 `0.2.1+8`，`release.py check` 与四个文件的 SHA-256 通过。冻结安装程序把 0.1.5+6 副本升级为 0.2.1+8，保留旧版，使用隔离资料启动并正常退出。
- 2026-12-25 12:52:10（北京时间）发布到正式入口，发行 `clients-0.2.1-8-a9f6807b-f8d62504`。Web 47 项资源、ZIP、APK、安装程序和签名清单均经 HTTPS 核对。数据库备份 `e22cc6e4-92af-459d-ba19-aba0aa27a40e`，后端 `20261224-ai-access-3addd04-r2` 与数据库 `0021_ai_changes` 未变。
- `check_published_update.cjs` 在真实 Chrome 的宽窄两种布局中均显示 `0.2.1+8` 且为最新版本，无页面错误。

## 发布与回退

- 安装程序：`https://home.ruibin-ningh.top:18473/downloads/0.2.1-8/FlowTrace-0.2.1-8-windows-x64-setup.exe`，SHA-256 `238cc4758f552d6849a2ea3cd10d016ad37ea5808b82ac04952ca1e222eb11f7`。
- 上一版 Web 为 `clients-0.2.0-7-3addd040-9fca456c`，备份在服务器 `/root/workspace/backups/flowtrace-clients-0.2.1-8-a9f6807b-f8d62504`，回退按[发布手册](../../deployment/updates/README.md#切换与恢复)。

## 未执行验证

- 未推送到 GitHub。安装程序未在用户电脑的默认位置运行。未在实体 Android 上覆盖升级。
- 没有在真实账号的长时间同步中观察耗电与流量。
