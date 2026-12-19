# 2026-12-20 交互体验与钱迹导入优化规划

> **任务**
> - 标识：ux-overhaul-plan
> - 状态：已交付（仅计划文档）

## 背景

用户原话：“这是我之前让 Codex 模仿的一个记账软件，要求似乎做了很多，但 UI 交互实在是太难用了，非常不人性化，也不够丝滑流畅。尤其是导入账单的那部分，你来计划优化方案”。本包只做调研和计划，不实施。

开工基线为 `main` / `92a2116`，领先 `origin/main` 2 个提交；工作区保留 2026-11-15 钱迹引导包的未提交改动（见[该包记录](2026-11-15_qianji-guided-import.md)），本包没有改动这些文件。执行环境为 Windows、Git Bash，日期按 Asia/Shanghai。未使用子代理。

## 行为变化

无。应用代码、测试、服务端、契约和部署均未改动。新增的[优化计划](../plans/ux-overhaul/plan.md)和[进度](../plans/ux-overhaul/progress.md)记录问题清单、默认决策、A–C 三阶段执行顺序和验收标准。

## 影响文件

- `AI/plans/ux-overhaul/plan.md`、`AI/plans/ux-overhaul/progress.md`：新建计划与恢复入口。
- `AI/logs/2026-12-20_ux-overhaul-plan.md`：本记录。
- `AI/README.md`：任务表新增本计划入口。该文件原本就带有 11-15 包的未提交修改，本次只新增一行。
- `AI/plans/README.md`：在“当前维护”中补充本计划。

已核对 `AI/modules/data-tools.md`、`AI/modules/client.md`：本包没有改变代码行为，无需修改。

## 已执行验证

只读核对了 `apps/flowtrace/lib/features/data_tools/stage_import_panel.dart`（状态机、映射下拉、预览行、二次确认、折叠区按钮）、`data_tools_page.dart`、`settings_page.dart:107` 入口、`management_page.dart` 的分类新建路径（`saveBatch`），以及服务端 `imports/qianji_template.py`（`TemplateMapping` 只接受已有 ID；预览 payload 含 `note`/`category_id`/`account_id`）、`staging_schemas.py`、`configuration/schemas.py`（`worker_poll_seconds` 默认 1.0）。查看了 `outputs/validation/humanized-import-20261115/` 的开始、分类、预览、失败截图，以及 `outputs/validation/ui-redesign/` 的首页和统计截图。

## 未执行验证

未运行 Flutter 测试、analyze、构建或浏览器旅程，因为本包没有代码改动。G3（记一笔页）只依据 P3 旧截图，阶段C开工前须复核当前页面。真实生产等待时长和 Web 性能未测量，已作为阶段0和 C5 的待办写入计划。未提交、推送或部署。
