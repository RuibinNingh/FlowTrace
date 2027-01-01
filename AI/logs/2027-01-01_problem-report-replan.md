# 2027-01-01 复核日志导出并重写计划

> **任务**
> - 标识：problem-report-replan
> - 状态：已交付

## 背景

用户原话：“复核我让gpt做的日志导出功能 / 我几乎感受不到变更,你审核一下代码,重新设计计划”。基线为 `70b0711`，分支 `people-upgrade`，开始时工作区干净。范围是复核和计划，不含代码修复与发布。关联计划为 [问题报告计划](../plans/runtime-logging-replay/plan.md)。

## 行为变化

无。客户端、服务端和生产环境都没有改动。计划主线由事件契约与重放器改为“问题报告”。

## 影响文件

- `AI/plans/runtime-logging-replay/plan.md`：重写，写入复核结论与新设计。
- `AI/plans/runtime-logging-replay/progress.md`：重写恢复入口。
- `AI/plans/README.md`、`AI/README.md`：更新计划名称与说明。
- `AI/logs/2027-01-01_problem-report-replan.md`：本记录。

## 已执行验证

- 阅读 `5b5cd2b` 的全部代码差异，以及客户端诊断、网络、同步、身份和服务端诊断、中间件、后台导出的现行代码。
- 用 `server/.venv` 运行仓库外的临时脚本，让最小应用抛出 `KeyError`：返回 500，stderr 只有 `internal_error`，没有异常类型和位置。
- 用同一环境在临时目录按默认上限写入 4 天、共约 6000 条记录并导出：得到 3428 条，止于第 3 天，当天最后写入的 `request_failed` 不在导出中。
- 用脚本比对错误码：`data/sync` 直接抛出 16 个码，11 个不在客户端名单内。
- 搜索确认 `case_id`、`parent_event_id` 与 6 个新增事件没有写入方。
- `AI/modules/diagnostics.md` 描述的 1 MiB 导出上限仍准确；它没有写明超限时舍弃哪一端，修复时再同步。

## 未执行验证

- 没有运行现有 Flutter 或服务端测试，因为没有改代码。
- “约 16 分钟冲掉记录”由代码中的间隔推算，没有实机计时。
- 没有读取生产诊断文件，生产上是否已经超过导出上限未知。
- 没有打开正式版页面；页面问题来自代码阅读。
