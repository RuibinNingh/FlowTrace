# 2026-12-31 运行日志与错误复盘规划

> **任务**
> - 标识为 `runtime-logging-replay-plan`
> - 状态为已交付

## 背景

用户原话为“规划一下日志功能的实现,目前实现的太简单,不能复盘好错误”。本次目标是基于现有代码给出可接续的日志与错误复盘实现计划。基线为当前工作区 `people-upgrade` 分支，执行环境为本地 FlowTrace 仓库，权限范围为读取代码、测试和文档并写入规划文档。关联计划为 `AI/plans/runtime-logging-replay/plan.md`。

## 行为变化

本任务没有改变客户端、服务端或生产环境行为。新增了运行日志与错误复盘计划、进度入口和本次任务记录。计划明确区分辅助诊断、正式回执和可重放材料，并要求先做脱敏契约与隔离重放器，再扩大日志内容。

## 影响文件

- `AI/plans/runtime-logging-replay/plan.md`。记录现状证据、目标模型、分期实现和验收边界。
- `AI/plans/runtime-logging-replay/progress.md`。提供后续恢复入口和当前状态。
- `AI/logs/2026-12-31_runtime-logging-replay-plan.md`。记录本次规划任务的事实边界和验证范围。
- `AI/plans/README.md`。需要补充新计划的导航入口。
- `AI/README.md`。需要补充日志与错误复盘的定位入口。

## 已执行验证

- 执行 `git status --short --branch`，确认当前分支为 `people-upgrade`，工作区已有状态保留，未建立新的代码提交。
- 读取 `AI/README.md`、`AI/plans/flowtrace/progress.md`、`AI/modules/diagnostics.md`、`AI/plans/README.md` 和 `AI/logs/README.md`。
- 读取 `.agents/skills/repo-collaboration-logging/SKILL.md`、`references/runtime-logging.md` 及规划模板。
- 静态核对服务端 `diagnostics` 包、HTTP 中间件、错误响应、同步写入、客户端诊断存储、客户端网络元数据和相关测试。
- 未运行代码测试、浏览器验证或生产命令，因为本次交付范围是规划文档。

## 未执行验证

未执行 `pytest`、`flutter test`、真实 HTTP、真实浏览器和生产环境检查。进入阶段一实现时，需要先补充诊断契约测试，再按计划执行隔离服务和真实浏览器验证。


## 2026-12-31 实现与验证补记
### 行为变化
- 服务端不再丢弃 `readiness_failed`，请求失败和请求结束事件包含阶段、事件 ID 和可重试提示。
- 客户端同步记录尝试 ID、阶段、序号和可重试判断。诊断页按尝试或操作聚合记录，点击单条记录查看关联 ID 与错误详情。

### 影响文件
- `server/src/flowtrace_server/diagnostics/__init__.py`
- `server/src/flowtrace_server/api/middleware.py`
- `server/tests/test_diagnostics.py`
- `apps/flowtrace/lib/data/diagnostics/client_diagnostics.dart`
- `apps/flowtrace/lib/data/sync/sync_engine.dart`
- `apps/flowtrace/lib/features/diagnostics/client_diagnostics_page.dart`
- `apps/flowtrace/pubspec.yaml`

### 已执行验证
- `flutter analyze --no-pub lib/data/diagnostics/client_diagnostics.dart lib/data/sync/sync_engine.dart lib/features/diagnostics/client_diagnostics_page.dart` 通过。
- `flutter test --no-pub test/diagnostics/client_diagnostics_test.dart test/diagnostics/client_diagnostics_page_test.dart` 5 项通过。
- `PYTHONPATH=server/src python -m pytest -q server/tests/test_diagnostics.py` 8 项通过。
- `test_import_diagnostics.py` 未完成，当前 Anaconda 的 `pwdlib` 与 `argon2` API 不兼容，未改动依赖锁文件。

### 未执行事项
正式发布、真实浏览器验证和 HTTPS 入口核对将在版本提交后执行。
