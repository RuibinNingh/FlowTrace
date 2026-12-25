# 2026-12-25 同步后检查更新与 0.2.1+8 构建

> **任务**
> - 标识：update-check-after-sync
> - 状态：进行中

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

## 未执行验证

- 未推送，未发布到生产。没有在真实账号的长时间同步中观察耗电与流量。
