# 跨轮计划约定

2027-01-01 [问题报告计划](runtime-logging-replay/plan.md)取代原“运行日志与错误复盘计划”，恢复入口为[其进度](runtime-logging-replay/progress.md)。目标是出错后导出一个能看懂原因的文件，2027-01-01 随 `0.6.0+13` 上线。

2026-12-27 [一起记的人与账号资料计划](people/plan.md)已随 0.5.0+11 上线。分[后端](people/backend-plan.md)和[前端](people/frontend-plan.md)两份，规则见[讨论记录](people/decisions.md)，另有[可点击示例](people/prototype/index.html)。接续先读[总进度](people/progress.md)和[后端验收进度](people/backend-progress.md)。

2026-12-23 新增[功能升级计划](feature-upgrade/plan.md)，包含备注标签搜索、AI 接入和液态玻璃，尚未实施。接续先读[其进度](feature-upgrade/progress.md)。

2026-12-20 [管理后台重构](admin-ui-overhaul/plan.md)已按[确认的原型](admin-ui-overhaul/prototype/index.html)部署。接续先读[后台进度](admin-ui-overhaul/progress.md)。

需要跨阶段或跨轮恢复的任务，建立 `AI/plans/主题/plan.md` 和 `progress.md`。简单且可当轮交付的任务直接使用任务日志，不额外制造计划文件。

- [计划模板](../../.agents/skills/repo-collaboration-logging/assets/templates/plan.md)：保留用户原话，写明完成状态、现状证据、范围、默认决策、执行顺序、验收与停止条件。
- [进度模板](../../.agents/skills/repo-collaboration-logging/assets/templates/progress.md)：记录当前阶段、基线、执行能力、已完成位置、未验证事项和下一项具体动作。

恢复工作时先读 `progress.md` 的状态块和下一步，再读对应的 `plan.md` 章节。更新进度时链接到实际任务记录，不复制完整命令回执；目标或范围发生变化时明确登记依据。

当前维护 [流迹完整开发计划](flowtrace/plan.md)，恢复入口为 [流迹计划进度](flowtrace/progress.md)。2026-10-21 已获开发授权，按依赖实施中；规划与开发的实际证据分别保存在 [任务日志目录](../logs/)。

2026-12-20 新增 [交互体验与钱迹导入优化计划](ux-overhaul/plan.md)，恢复入口为 [其进度](ux-overhaul/progress.md)；用户需求、UI 设计规范和可点击示例也放在该目录；示例 v1 已确认，Flutter 主流程已落地，正在补齐剩余页面、后端联调与三端验收。
