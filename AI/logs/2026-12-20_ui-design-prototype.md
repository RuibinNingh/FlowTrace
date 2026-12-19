# 2026-12-20 UI 设计规范与可点击示例 v1

> **任务**
> - 标识：ui-design-prototype
> - 状态：已交付（示例与文档；Flutter 未改）

## 背景

用户对第一版[优化计划](../plans/ux-overhaul/plan.md)回复：“都可以，还有对 UI 进行大规模重构，这完全不是我想要的简洁风格。一点设计感也没有，你详细规划 UI 是什么样的，以及记录用户需求，完成后做一个示例 UI 我看看”。

“都可以”确认了 D1（缺分类时默认新建同名分类）、D2（取消导入二次确认）、阶段B（允许改后端），以及先把 11-15 包保存为本地提交。本包交付需求记录、详细设计规范和可离线打开的示例，不改 Flutter 代码。

开工基线为 `main` / `92a2116`，工作区带有 11-15 包的未提交改动和[上一包](2026-12-20_ux-overhaul-plan.md)的计划文档。环境为 Windows、Git Bash、Node 22.20，使用 Codex 运行时目录中的 Playwright 驱动本机 Chrome。未使用子代理。

## 行为变化

- **Git**：11-15 包的 18 个文件保存为本地提交 `6a456e3`（“Guide Qianji import through one three-step flow”），不包含本轮新增的文档行；未推送。
- **新增**[用户需求记录](../plans/ux-overhaul/requirements.md)：按日期保存 6 条用户原话、已确认的决定、R1–R8 需求及验收标准、边界，以及 4 个待用户回答的问题。
- **新增**[UI 设计规范](../plans/ux-overhaul/design-spec.md)：“纸面账页”方向，包括五条原则、亮暗色令牌和实测对比度、字体与字号、组件规范、880 断点与信息架构调整表、9 个页面的规范（导入四步与后端状态一一对应）、状态反馈、动效清单、术语对照表、可访问性，以及 Flutter 落地映射。
- **新增**示例 `AI/plans/ux-overhaul/prototype/`：`index.html`、`styles.css`、`app.js`、`data.js`，另有 `fonts/manrope-latin.woff2` 和 `fonts/OFL.txt`。原生 JS 编写，无外部依赖，可离线打开；Logo 引用现有 `apps/flowtrace/assets/branding/flowtrace-icon.png`。可以切换手机、桌面、并排视图和亮暗色；Tweaks 面板可调强调色、底色、密度、动效和导入场景。可点击的路径包括流水（列表 / 日历）、统计（柱状图悬停）、资产、我的、记一笔（键盘、算式、再记、撤销）、账单详情与删除，以及钱迹导入全流程（选择文件、读取、核对分类、选择分类、预览筛选、导入、完成、查看账单、撤销、出错场景、放弃）。
- **更新**[计划](../plans/ux-overhaul/plan.md)与[进度](../plans/ux-overhaul/progress.md)：记录已确认的决定，新增阶段1（设计系统），阶段C 改为全部页面重做，并加入示例确认环节。
- `AI/README.md` 当前任务行改为指向本包。

## 影响文件

- `AI/plans/ux-overhaul/requirements.md`、`design-spec.md`、`prototype/`（新增）；`plan.md`、`progress.md`（更新）。
- `AI/logs/2026-12-20_ui-design-prototype.md`（本记录）；`AI/README.md`（入口行）。
- 已核对 `AI/modules/client.md`、`AI/modules/data-tools.md`、`AI/modules/workspace.md`：没有改应用代码，也没有改根目录结构（示例放在计划目录内），因此无需修改。`AI/plans/README.md` 在上一包已加入计划入口，本包不变。
- 忽略目录中的证据：`outputs/validation/ux-overhaul/01–17*.png`；脚本 `work/ux-proto/shoot.cjs`、`debug*.cjs`。

## 已执行验证

- `git diff --cached --stat`：提交前确认只暂存 11-15 包的 18 个文件，且 `AI/README.md` 不含本轮新增的计划行；`git log --oneline -3` 显示 `6a456e3`。
- `NODE_PATH=…/codex-primary-runtime/dependencies/node/node_modules node work/ux-proto/shoot.cjs outputs/validation/ux-overhaul AI/plans/ux-overhaul/prototype/index.html`：1800×1000、并排视图，两个应用实例各走完整条路径，共生成 17 张截图，`pageerror` 和 console error 均为空。前后运行 7 次，期间发现并修复以下问题：
  1. Playwright 点到隐藏的侧栏元素超时，改为只点可见元素；
  2. “重置示例”没有清掉已打开的对话框；
  3. 按钮重置样式优先级过高，吃掉了行、键盘、标签的内边距和背景，改用 `:where()`；
  4. 外壳类名 `.bar` 与图表 SVG 的 `.bar` 冲突，导致空白日的占位条被拉高到 56px，通过 `debug2.cjs` 用 `elementsFromPoint` 定位后改名为 `.topbar`；
  5. 小额柱子的圆角越过基线；
  6. 退款筛选下的月小计把退款写成了“支出”。

  截图在每次修改后逐张人工查看。
- 对比度用 Python 按 WCAG 公式计算：原收入绿 `#2B8762` 在底色上为 3.99:1，改为 `#217555`（5.06:1）；原 `ink-3` 为 2.48:1，改为 `#85837A`（3.42:1），并规定只作装饰；导航未选中项和图表刻度改用 `ink-2`（4.89:1）。
- 本地链接检查见交付前核对。

## 未执行验证

- 未运行 Flutter 测试、analyze 或构建，因为没有改应用代码。
- 示例只在 Chrome 无头模式下验证，没有在 Edge、Safari、Firefox 或手机真机上打开过，也没有测试屏幕阅读器。
- 拖放文件只做了视觉反馈，没有接真实文件；搜索、编辑、年视图等标为“示例未包含”。
- 计划、规范和示例文件尚未提交；`6a456e3` 未推送；没有部署。额度接口不可用，当前额度未知。
