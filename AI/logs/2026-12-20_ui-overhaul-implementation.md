# 2026-12-20 「纸面账页」前端落地与自动同步

> **任务**
> - 标识：ui-overhaul-implementation
> - 状态：已交付（仅本地提交，未推送、未部署）

## 背景

用户确认示例 v1 后原话：“这个风格就好 / 你把前端落地 / 真正的做出来 / 后端啥的我会让GPT负责,你只写后端的计划(可以随时改,按你做的来) / 然后我一个要求就是自动同步 / 你要保证的就是AI不再需要这么高的设计阻力就能把控件之类的做好 / 开始吧”。示例默认样式（品牌蓝、暖纸、舒适、动效开）为定稿方向。计划与恢复入口见[进度](../plans/ux-overhaul/progress.md)。

基线 `959758c`（计划与示例提交），Windows、Git Bash、Flutter 3.38.3、Node 22 + Playwright（Codex 运行时目录）驱动本机 Chrome。子代理每批最多 2 个，各负责互不重叠的目录。第一轮额度用尽时停止了导入与统计两个子代理；续作开始时工作区已回到 `349d97b` 的干净状态（两块半成品不在磁盘上，也没有 stash），两块从已提交状态重新开始。

## 行为变化

- **设计系统**（`349d97b`）：`lib/ui/` 令牌（`FlowTokens` 亮/暗）、`FlowText/FlowSpace/FlowRadius/FlowMotion/FlowLayout`；`AppTheme` 由令牌显式生成全部 Material 主题；内置 Manrope 四个字重（OFL，hash 见 `assets/fonts/README.md`）；组件 `Ft*`；使用手册 `lib/ui/README.md`；组件陈列 `/ui-gallery`；守门测试 `test/ui/ui_guardrails_test.dart`（新增硬编码样式即失败，旧文件按数量棘轮）。`AGENTS.md` 增加“界面工作”规则和三条映射。
- **自动同步**：`lib/app/auto_sync.dart`，见[客户端同步模块](../modules/client-sync.md)。
- **外壳与页面**：底部五项导航 / 880 宽屏侧栏；流水（大数字、按日细线列表、日历切换、宽屏概览）、我的、记一笔、账单详情、设置、同步与备份（`349d97b`）；随手备注、账号页（`5ae831c`）。
- **真实渲染修正**（`2b7d52e`）：预算/排行进度条填充高度为 0、右侧数值被等分弹性布局推到中间、大数字货币符号位置、手机月份标题被截断；合成预览种子中账单与预算 ID 冲突导致预览启动失败。
- **统计 / 日历 / 预算 / 资产**（`a0e2b95`，子代理）：见 [报表模块](../modules/reporting.md)、[资产模块](../modules/assets.md)；同时修正组件库 `FtActionBar` 宽屏展开按钮崩溃、`FtPillButton` 大字号溢出，并新增 `test/ui/ui_components_test.dart`。
- **钱迹导入三步引导**（`64fe33a`，子代理 + 收尾修正）：见[数据工具模块](../modules/data-tools.md)。
- **后端计划**：[backend-plan.md](../plans/ux-overhaul/backend-plan.md) 8 项（S1 同步通知、I1 预览汇总为 P0）。

## 影响文件

`apps/flowtrace/lib/ui/**`、`lib/app/{app_theme,app_controller,auto_sync,flowtrace_app}.dart`、`lib/main.dart`、`lib/features/{home,shared,settings,sync,drafts,entry,transactions}/`、`lib/features/identity/account_page.dart`、`assets/fonts/`、`pubspec.yaml`、`lib/core/config/bundled_licenses.dart`、对应测试、`tool/ui_preview.dart`、`tests/e2e/ui-redesign/serve_preview.py`、`tests/e2e/ux-overhaul/journey.cjs`；文档 `AGENTS.md`、`AI/README.md`、`AI/modules/{ui-kit,client,client-sync,entry,preferences,transactions}.md`、`AI/plans/ux-overhaul/`。

## 已执行验证

- 分次定向测试（均通过）：`test/ui` 3、`test/app` 5、`test/entry/home_page_test.dart`+`home_quick_entry_test.dart`+`test/widget_test.dart` 10、记一笔/详情子代理报告 `test/entry` 54、设置相关 `test/widget_test.dart test/identity test/preferences test/ui` 56、`test/sync/sync_page_test.dart` 2、随手备注 5、账号相关 47、修正后首页+守门 12。改动范围 `flutter analyze` 无问题；整工程 analyze 另有一条既有 info（`lib/data/receipts/receipt_history_repository.dart`）和一条既有 error（`test/receipts/receipt_history_repository_test.dart:274` `_PauseCommit.intercept` 未定义），均非本任务改动。
- 测试中途发现并修正：底部导航“＋”撑满高度把页面压成 0 高；Ctrl+Alt+N 在账本 ID 解析前失效；自动同步后到的去抖会取消已排队的立即同步。
- 真实浏览器：从 `2b7d52e` 的干净 worktree 构建 `tool/ui_preview.dart`（release，绝对输出路径；相对路径在 Windows 会导致 shader 写入失败），`seal_release.py` 45 项资源，回环端口静态服务；`node tests/e2e/ux-overhaul/journey.cjs light|dark <port>` 各 12 步全部通过、页面异常 0、外部请求 0。首次构建暴露的预览种子 ID 冲突用 profile 构建定位后修正。截图在忽略目录 `outputs/validation/ux-overhaul-flutter/`，已逐张人工查看。

- 续作补充：两个子代理完成后，`flutter test --no-pub`（全量）1044 通过 / 8 按设计跳过 / 仅 `test/receipts` 既有编译错误；其间修正了本任务引起的 `sync_page_live_test`（5 项，文案与按钮类型）和 `search_preferences_test`（返回按钮改为 `BackButton`）。`test/data_tools`+`test/ui` 139 通过。导入预览 `tool/import_preview.dart` release 构建 + `serve_guided_preview.py`（127.0.0.1:18208）+ `node tests/e2e/ux-overhaul/import_journey.cjs`：首轮停在“正在读取”，经诊断信息与服务端日志定位为轮询收敛缺陷并修正，复跑通过（3 次点击、无技术词、导入前无 apply、撤销先确认），截图在 `outputs/validation/ux-overhaul-import/`。所有回环预览进程已按端口停止，临时 worktree 已删除。

## 未执行验证

- 未做 Android/Windows 原生构建与真机验证；未连接真实服务器验证自动同步与导入（导入浏览器旅程为真实 Python 解析器 + 内存模拟 stage/job，不写数据库）。
- 管理、搜索、批量/移动、诊断、保护页未重做（已继承新主题）。
- 未推送、未部署。额度接口不可用，当前额度未知。
