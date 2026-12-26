# 界面组件库与设计系统

> - 职责：第二版「轻重」的设计令牌、Material 主题、共享组件、组件陈列页与样式守门测试；所有客户端页面的唯一样式来源。
> - 入口：`apps/flowtrace/lib/ui/`（`ui.dart` 汇总导出、`README.md` 使用说明）、`lib/app/app_theme.dart`、`lib/ui/gallery/ui_gallery_page.dart`（路由 `/ui-gallery`）、字体 `assets/fonts/`（Barlow、思源黑体）。
> - 不变量：页面不硬编码颜色/字号/阴影/渐变；账单和金额是实的，只有浮起来的控件是玻璃；粗细只由 `FlowHeft` 按金额给，隐藏金额时传 0；支出用墨色不用红色；`ink3` 不写需要读的信息；强调色每屏只给一个主按钮和当前位置；破坏性操作才弹确认；动效走 `FlowMotion.of` 并遵守系统减少动态效果。
> - 必跑测试：`flutter test test/ui test/app`；改组件后加跑用到它的页面测试（`test/entry/home_page_test.dart` 等）。
> - 相关：[UI 设计规范](../plans/ux-overhaul/design-spec.md)、[示例](../plans/ux-overhaul/prototype/index.html)、[优化计划](../plans/ux-overhaul/plan.md)、[客户端](client.md)。

## 当前行为

2026-12-27 新增和人有关的组件：`FtFace`（头像，没有照片时是一笔手写线）、`FtBookPick`（勾选账本，勾和名字分开点）、`ft_people.dart`（按人的柱）、`ft_asks.dart`（等你回答的事）、`ft_qr.dart`、`ft_crop.dart`、`ft_panel.dart`、`ft_fill.dart`（斜线等填法）。写淡只有一个意思：不算进上面那个数；快照不写淡，数字画成空心。见[记录](../logs/2026-12-27_people-client.md)。

2026-12-26 新增统计用的五张顶部图：`FtRiver`（总数分成几股）、`FtBeat`（花一次落一个点）、`FtStairs`（从上个月走到这个月）、`FtCups`（一排上限），以及正文里的 `FtWords`、`FtLimit`、`FtDotStrip`、`FtWeekBars`、`FtMonthTable`。`FtPlanBand` 已移除，由 `FtCups` 加 `FtLimit` 代替。`FtTopPage.toTop` 用于在正文里点了一项、变化却在顶部图里的情况。选新图前先问这页回答什么问题，不要每页重复同一种画法。

`FtGlassHost.steady`（页面里读 `context.glassSteady`）对应设置里的“滑过时按钮不变形”，默认开：水滴从按钮底下过去，只折射背后的内容；关掉后水滴在按钮上面。图上的水滴（`FtDrop.picture`）不受影响。切换选项时 `FtDock` 和 `FtNavBar` 会自己滑一遍给人看。见[记录](../logs/2026-12-26_ui-v4-client.md)。

2026-12-26 所有主要页面改用 `FtTopPage`：顶部的蓝里是标题、一个数字、一张图和一排选项，正文用 `FtBlock` / `FtSplit`。新增占比带、预算带、细柱、余额线、权限灯、书架、搜索框和密钥等组件，用法见 [组件库 README](../../apps/flowtrace/lib/ui/README.md) §三，样例在 `/ui-gallery`。`FtCopyField` 由 `FtSecret` 代替。正文里取边距用 `FtPad`，不要用页面自己的 context。带底部按钮的页面会把轻提示抬到按钮上方。见[记录](../logs/2026-12-26_ui-v3-client.md)。

2026-12-26 换分类的过渡：`FtTopFigure.turn` 换了，数字就从旧的数过去；`FtTrace` 的 `id` 不变时线变形到新的数，换了才从头走一遍；`FtSwap` 让旧内容淡下去再换成新的。三者共用 `FlowMotion.turn` / `leave` / `base`。`FtOptions` 按选中时的粗细留宽度，选中项会自动滚进可见范围；键盘焦点的底色只在真用键盘时出现。

2026-12-26 选项行上的水滴（`FtDrop` / `FtOptions`）可以按住：玻璃滑到手指下面并跟着走，松开才切换；单击、键盘和读屏由选项自己处理。网页版的按下事件会被 Flutter 扣住约 0.2 秒，水滴和底部导航用 `early_press.dart` 直接听浏览器。`FtSegmented` 改用同一颗水滴，不再有灰底。`FtGlass` 每帧核对背后的画面，没变就沿用上一次画好的；`sliding` 用于玻璃在一小块不动的画面上滑，那块只截一次。会动的玻璃要放在自己的 `RepaintBoundary` 里，并且不能触发外层重新排版，否则别的玻璃会跟着重画。见[本次记录](../logs/2026-12-26_ui-v3-client.md)。以下为此前快照。

2026-12-26 换成第二版（[设计规范](../plans/ux-overhaul/design-spec.md)、[本次记录](../logs/2026-12-26_ui-v2-client.md)）。底色改白，新增顶部蓝色块的颜色；数字和拉丁字母改用 Barlow，中文补了 Medium 和 SemiBold 两个真字重（常用字子集），Manrope 已移除。新增 `FtTopArea` / `FtTopFigure`（`ft_top.dart`）、`FtTrace`（`ft_trace.dart`）、`FtDrop` / `FtOptions`（`ft_drop.dart`）、`FtDayBlock` / `FtBillLine`（`ft_ledger.dart`）、`FtCell` / `FtInputCell` / `FtChoice` / `FtKeypad` / `FtPlate`（`ft_form.dart`）。`FtInputCell` 的名字归输入框所有，读屏能念出来。`FtSectionHeader` 的说明过长时省略，不再溢出。移除 `FtBarLayout`（宽屏悬浮工具条）。液态玻璃改为默认打开，开关在「设置 → 质感」。陈列页 `/ui-gallery` 不再在应用里放入口。以下为此前快照。

2026-12-24 新增测试版液态玻璃，默认关闭。`FtGlass`（`ft_glass.dart`）截取背后一小块画面，交给 `shaders/ft_glass.frag` 折射，三端同一做法；`FtNavBar`（`ft_nav.dart`）、`FtMenuButton` / `showFtMenu`（`ft_menu.dart`）、`FtBarLayout`（`ft_page.dart`）和弹层、提示会按 `context.glass` 自己切换，页面不写玻璃代码。画面跟不上时自动退回磨砂。守门测试另外禁止页面直接使用 `BackdropFilter`、着色器、`PopupMenuButton` 和 `showMenu`。用法见组件库 README 4.8，证据见[本次记录](../logs/2026-12-24_feature-upgrade-glass.md)。

2026-12-24 新增 `FtNoteField`、`FtTagChip`、`FtConditionChip`（`ft_input.dart`）；`FtLedgerRow` 可以显示用户标签和标出命中文字；`FtTag` 过长时省略。

2026-12-20 FtPillButton 支持长按。showFtToast 显式使用浮动样式，操作提示也在 3.2 秒后消失。账单的短时撤销统一走 features/shared/bill_undo.dart。

2026-12-20 建立。`FlowTokens`（`ThemeExtension`）提供亮/暗两套颜色；`FlowText`、`FlowSpace`、`FlowRadius`、`FlowMotion`、`FlowLayout`（880 宽屏断点）提供字体、间距、圆角、时长和布局常量。`AppTheme.build` 由令牌显式生成 `ColorScheme` 和全部常用 Material 控件主题，所以尚未迁移的旧页面也自动换成新底色、按钮、输入框、对话框和弹层样式。数字和拉丁字母使用内置 Manrope（OFL，来源与 hash 见 `assets/fonts/README.md`），中文回落到内置 Noto Sans CJK SC Regular；中文粗体依赖引擎合成，未另带 Medium 字重。

组件（均从 `lib/ui/ui.dart` 导出）：页面骨架 `FtPage`/`FtTopBar`/`FtReadable`/`FtActionBar`/`FtHeroBlock`；数字 `FtHeroNumber`/`FtLabel`/`FtAmount`/`FtKeyValues`；列表 `FtDayHeader`/`FtLedgerRow`/`FtSectionHeader`/`FtGroup`/`FtListItem`/`FtSwitchItem`/`FtChoiceItem`；字标 `FtGlyph`（按完整字形取首字）、账本或标签颜色 `FtColorSwatch`；控件 `FtButton`/`FtTextAction`/`FtSegmented`/`FtFilterChip`/`FtChipRow`/`FtPillButton`/`FtTag`；数据 `FtMeter`/`FtRankItem`/`FtBarChart`；反馈 `FtEmpty`/`FtBanner`/`FtStepBar`/`FtProgressList`/`FtSyncBadge`/`showFtToast`；弹层 `showFtSheet`/`FtSheetHeader`/`FtPickItem`/`FtPickGroup`/`showFtConfirm`。每个组件的用途、配方和禁止事项写在 `lib/ui/README.md`，那是给人和 AI 的操作手册。

`test/ui/ui_guardrails_test.dart` 扫描 `lib/features/`：新增 `Color(0x…)`、`Colors.xxx`（transparent 除外）、数字 `fontSize:`、`BoxShadow`、`LinearGradient` 会失败；旧页面例外表已清空并移除。另检查 `lib/ui/ft_*.dart` 都从 `ui.dart` 导出、每个 `Ft*` 类都写进 README。

`/ui-gallery` 陈列全部令牌与组件，只供做界面的人用，应用内没有入口。

## 给 AI 的做页面流程

1. 读 `apps/flowtrace/lib/ui/README.md`（五条规矩、令牌速查、组件清单、配方、禁止事项、自查清单）。
2. 在 `/ui-gallery` 或 README 配方里找最接近的组合，直接拼；不要自己定颜色、字号、间距。
3. 文案按设计规范 §8 术语表写；按钮写“动作 + 对象”。
4. 跑 `flutter test test/ui` 和相关页面测试；页面行为变化按 `AGENTS.md` 用隔离预览在真实浏览器看手机、桌面、暗色。
5. 确实缺组件：加到 `lib/ui/ft_*.dart`、`ui.dart` 导出、README 清单、陈列页示例、`test/ui/` 测试，并在设计规范登记。

## 已知缺口

- 玻璃在连续很久的拖动中可能退回磨砂（`FtGlassHost` 发现一成以上的画面慢于 16.7 毫秒，连着两次就退回，重开应用才恢复）。2026-12-26 在无界面 Chrome 里连续拖约 8 秒能复现，`0.4.0+10` 和本次的表现相同；真机上是否发生没有测。
- 中文 Medium/SemiBold 只含常用字，少见字回落常规体；Web 首屏字体体积未优化。
- `FtBarChart` 只支持单系列柱状图，累计走势用 `FtTrace`；其他多系列或折线仍用统计页原有实现（迁移中）。
- 自定义分类字标需要后端契约 `category-glyph-v1`（见[后端计划](../plans/ux-overhaul/backend-plan.md) C1）。
