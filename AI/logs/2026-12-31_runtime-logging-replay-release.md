# 2026-12-31 运行日志与错误复盘实现及发布

> **任务**
> - 标识：runtime-logging-replay-release
> - 状态：已交付

## 背景

用户要求修复日志复盘问题、改善交互并发布新版本，随后明确“暂时不上传 GitHub”。代码与客户端版本已在 `people-upgrade` 分支提交为 `5b5cd2bfea3051f708016bc9b0168c74a04322de`，版本为 `0.5.1+12`。该提交和 GitHub Release 已在“暂时不上传 GitHub”指示到达前推送和公开。该指示到达后没有再执行 GitHub 推送或上传。本次记录补齐发布与生产验收事实，不撤下已经公开的 Release。

## 行为变化

- 服务端诊断白名单接纳 `readiness_failed`，并对请求失败、终态及相关诊断增加安全的事件、尝试、案例、阶段、序号和可重试字段。
- 客户端同步开始、完成和失败记录关联尝试 ID。诊断页可按尝试或操作聚合记录，并查看阶段、错误码、关联 ID、重试建议和时间线详情。
- 生产客户端版本更新为 `0.5.1+12`。正式 HTTPS 检查在桌面和手机视口均确认版本正确，49 项 Web 资源就绪且无页面错误。
- 本轮只完成最小同步诊断时间线。统一 v2 契约、完整业务生命周期、案例创建和导出、附件及导入适配、隔离重放仍未完成。

## 影响文件

- `AI/README.md`、`AI/plans/README.md`：指向本轮复盘计划和发布记录。
- `AI/modules/client.md`、`AI/modules/client-updates.md`：更新当前生产版本及正式发布入口。
- `AI/plans/runtime-logging-replay/plan.md`、`progress.md`：记录实现切片、当前限制和恢复动作。
- `AI/logs/2026-12-31_runtime-logging-replay-release.md`：本轮执行与发布证据。

## 已执行验证

- `flutter analyze --no-pub lib/data/diagnostics/client_diagnostics.dart lib/data/sync/sync_engine.dart lib/features/diagnostics/client_diagnostics_page.dart`：通过。
- `flutter test --no-pub test/diagnostics/client_diagnostics_test.dart test/diagnostics/client_diagnostics_page_test.dart`：5 项通过。
- `PYTHONPATH=server/src python -m pytest -q server/tests/test_diagnostics.py`：8 项通过。
- Chrome 正式 HTTPS 回执 `outputs/validation/P6/2275864f-2c0e-485e-85da-fd26ec9b8fed/receipt.json`：桌面 1280px 和手机 390px 均报告当前版本 `0.5.1+12`，49 项资源就绪，`passed: true`，没有页面错误。
- 本地发行清单 `outputs/releases/FlowTrace-0.5.1+12/release-manifest.json` 与 `SHA256SUMS.txt` 记录了版本、来源提交和四个产物摘要。Windows ZIP 为 `53487b00d9ab9c2f6e6741aba8c943ff312b02d3691c2d3ee49dbdcad45acf6a`，Android APK 为 `744339a34bc2c4ddf69e3becd010c1962af3b44eb09b1851548eea36b78e7532`，Web ZIP 为 `d43ed8b2c2dbeff20feb34903c3c85a9a8e36d8adedd31272c84a35653d79ee0`，Windows 安装程序为 `4717d05dfa00698474c032f40ff4180589bdb07f1e6362df65c0bc61c4ceb147`。
- 用户暂缓 GitHub 上传的指示之后，本轮仅核对本地文档和工作区；没有执行新的远端操作。

## 未执行验证

- `server/tests/test_import_diagnostics.py` 未能通过，当前 Anaconda 环境里的 `pwdlib` 与 `argon2` API 不兼容。未修改业务依赖或锁文件。需要在兼容依赖环境复跑，才能验收导入诊断路径。
- 未完成 Windows 或 Android 实际安装升级验收。本轮正式 HTTPS 回执验收 Web 入口，发行清单记录了原生包摘要。
- 未实现或验证案例导出和隔离重放，因此版本不具备完整错误复现能力。
- GitHub Release 在暂停指示前已经公开。没有删除它或远端标签，因为用户没有要求撤下已公开内容。
