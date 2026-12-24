# 界面组件库与设计系统

> - 职责：「纸面账页」设计令牌、Material 主题、共享组件、组件陈列页与样式守门测试；所有客户端页面的唯一样式来源。
> - 入口：`apps/flowtrace/lib/ui/`（`ui.dart` 汇总导出、`README.md` 使用说明）、`lib/app/app_theme.dart`、`lib/ui/gallery/ui_gallery_page.dart`（路由 `/ui-gallery`）、字体 `assets/fonts/Manrope-*.ttf`。
> - 不变量：页面不硬编码颜色/字号/阴影/渐变；支出用墨色不用红色；`ink3` 不写需要读的信息；强调色每屏只给一个主按钮和当前位置；破坏性操作才弹确认；动效走 `FlowMotion.of` 并遵守系统减少动态效果。
> - 必跑测试：`flutter test test/ui test/app`；改组件后加跑用到它的页面测试（`test/entry/home_page_test.dart` 等）。
> - 相关：[UI 设计规范](../plans/ux-overhaul/design-spec.md)、[示例](../plans/ux-overhaul/prototype/index.html)、[优化计划](../plans/ux-overhaul/plan.md)、[客户端](client.md)。

## 当前行为

2026-12-24 新增测试版液态玻璃，默认关闭。`FtGlass`（`ft_glass.dart`）截取背后一小块画面，交给 `shaders/ft_glass.frag` 折射，三端同一做法；`FtNavBar`（`ft_nav.dart`）、`FtMenuButton` / `showFtMenu`（`ft_menu.dart`）、`FtBarLayout`（`ft_page.dart`）和弹层、提示会按 `context.glass` 自己切换，页面不写玻璃代码。画面跟不上时自动退回磨砂。守门测试另外禁止页面直接使用 `BackdropFilter`、着色器、`PopupMenuButton` 和 `showMenu`。用法见组件库 README 4.8，证据见[本次记录](../logs/2026-12-24_feature-upgrade-glass.md)。

2026-12-24 新增 `FtNoteField`、`FtTagChip`、`FtConditionChip`（`ft_input.dart`）；`FtLedgerRow` 可以显示用户标签和标出命中文字；`FtTag` 过长时省略。

2026-12-20 FtPillButton 支持长按。showFtToast 显式使用浮动样式，操作提示也在 3.2 秒后消失。账单的短时撤销统一走 features/shared/bill_undo.dart。

2026-12-20 建立。`FlowTokens`（`ThemeExtension`）提供亮/暗两套颜色；`FlowText`、`FlowSpace`、`FlowRadius`、`FlowMotion`、`FlowLayout`（880 宽屏断点）提供字体、间距、圆角、时长和布局常量。`AppTheme.build` 由令牌显式生成 `ColorScheme` 和全部常用 Material 控件主题，所以尚未迁移的旧页面也自动换成新底色、按钮、输入框、对话框和弹层样式。数字和拉丁字母使用内置 Manrope（OFL，来源与 hash 见 `assets/fonts/README.md`），中文回落到内置 Noto Sans CJK SC Regular；中文粗体依赖引擎合成，未另带 Medium 字重。

组件（均从 `lib/ui/ui.dart` 导出）：页面骨架 `FtPage`/`FtTopBar`/`FtReadable`/`FtActionBar`/`FtHeroBlock`；数字 `FtHeroNumber`/`FtLabel`/`FtAmount`/`FtKeyValues`；列表 `FtDayHeader`/`FtLedgerRow`/`FtSectionHeader`/`FtGroup`/`FtListItem`/`FtSwitchItem`/`FtChoiceItem`；字标 `FtGlyph`（按完整字形取首字）、账本或标签颜色 `FtColorSwatch`；控件 `FtButton`/`FtTextAction`/`FtSegmented`/`FtFilterChip`/`FtChipRow`/`FtPillButton`/`FtTag`；数据 `FtMeter`/`FtRankItem`/`FtBarChart`；反馈 `FtEmpty`/`FtBanner`/`FtStepBar`/`FtProgressList`/`FtSyncBadge`/`showFtToast`；弹层 `showFtSheet`/`FtSheetHeader`/`FtPickItem`/`FtPickGroup`/`showFtConfirm`。每个组件的用途、配方和禁止事项写在 `lib/ui/README.md`，那是给人和 AI 的操作手册。

`test/ui/ui_guardrails_test.dart` 扫描 `lib/features/`：新增 `Color(0x…)`、`Colors.xxx`（transparent 除外）、数字 `fontSize:`、`BoxShadow`、`LinearGradient` 会失败；旧页面例外表已清空并移除。另检查 `lib/ui/ft_*.dart` 都从 `ui.dart` 导出、每个 `Ft*` 类都写进 README。

`/ui-gallery` 陈列全部令牌与组件，入口“我的 → 帮助与反馈 → 界面组件”。

## 给 AI 的做页面流程

1. 读 `apps/flowtrace/lib/ui/README.md`（五条规矩、令牌速查、组件清单、配方、禁止事项、自查清单）。
2. 在 `/ui-gallery` 或 README 配方里找最接近的组合，直接拼；不要自己定颜色、字号、间距。
3. 文案按设计规范 §8 术语表写；按钮写“动作 + 对象”。
4. 跑 `flutter test test/ui` 和相关页面测试；页面行为变化按 `AGENTS.md` 用隔离预览在真实浏览器看手机、桌面、暗色。
5. 确实缺组件：加到 `lib/ui/ft_*.dart`、`ui.dart` 导出、README 清单、陈列页示例、`test/ui/` 测试，并在设计规范登记。

## 已知缺口

- 中文没有独立 Medium/SemiBold 字重文件，粗体为合成效果；Web 首屏字体体积未优化。
- `FtBarChart` 只支持单系列柱状图；多系列或折线仍用统计页原有实现（迁移中）。
- 自定义分类字标需要后端契约 `category-glyph-v1`（见[后端计划](../plans/ux-overhaul/backend-plan.md) C1）。
