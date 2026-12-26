# 流迹 UI 组件库（`lib/ui/`）

这是客户端界面的**唯一样式来源**。做任何页面或控件之前先读完这一页（约 5 分钟），照着“配方”拼，不需要自己设计。

- 设计依据：[UI 设计规范](../../../../AI/plans/ux-overhaul/design-spec.md)，先看其中的“第二版”。
- 可点击参考：[示例 v3](../../../../AI/plans/ux-overhaul/prototype-v3/index.html)，浏览器直接打开。
- 组件实物：路由 `/ui-gallery`，亮暗色都能看。它是给做界面的人用的，应用里不放入口。
- 守门测试：`test/ui/ui_guardrails_test.dart` 会拦住在 `lib/features/` 里新增的硬编码颜色和字号。

## 一、七条规矩

最前面两条是流迹自己的样子，别的记账应用没有：

- **花得越多，笔画越重**：流水里的标题和金额按这笔有多大决定粗细，用 `FlowHeft`。金额隐藏时一律传 0，不然粗细会泄露大小。走势线本身粗细一致。
- **账是实的，手碰的是玻璃**：账单、金额、顶部的蓝都是实色；只有浮着的导航、弹层、菜单、电脑上的记一笔是玻璃。水滴只表示“你现在在这儿”，用 `FtDrop` / `FtOptions`。

其余五条：

1. **一屏一个大数字**：放在顶部的蓝里，用 `FtTopFigure`；下面最多一张图，其余信息退到第二层级。
2. **细线代替卡片**：列表直接铺在底色上，账单用 `FtDayBlock` + `FtBillLine`，分类、账户、月份这些合计用 `FtLine`，设置用 `FtGroup`。不要用 `Card` 包列表，不要加阴影。
3. **一屏一个主按钮**：只有“下一步要做的事”用 `FtButton`（主按钮）；其他用 `FtButton.quiet` / `FtButton.text`。
4. **说人话**：界面文字不能出现实现层的词（暂存、解析、资源、授权、释放、会话、资料空间、错误码、任务 ID、请求 ID……）。错误先说哪里有问题，再说怎么做；诊断信息只放进“复制诊断信息”。
5. **动效只表达因果**：用组件自带的动效即可；自己加动画时时长从 `FlowMotion` 取，并用 `FlowMotion.of(context, …)`，系统关闭动画时会自动变 0。

## 二、令牌速查（`flow_tokens.dart`）

```dart
import '../../ui/ui.dart';
final t = context.ft;            // 颜色
FlowText.body                    // 字体
FlowSpace.x4 / FlowSpace.page(context)   // 间距
FlowRadius.control               // 圆角
FlowMotion.base                  // 时长
FlowLayout.isWide(context)       // ≥880 宽屏
```

| 令牌 | 用途 |
|---|---|
| `t.top` / `t.onTop` / `t.onTop2` | 顶部那块蓝，和它上面的主要文字、次要文字；只由 `FtTopArea` 使用 |
| `t.ground` | 页面底色 |
| `t.surface` | 弹层、键盘、对话框 |
| `t.surface2` | 字标底、分段底、浅按钮、按下态 |
| `t.line` / `t.lineStrong` | 1px 细线 / 拖动条、虚线框 |
| `t.ink` | 主文字、支出金额、柱子 |
| `t.ink2` | 次要文字（可读，对比度 ≥ 4.5） |
| `t.ink3` | **只作装饰**（箭头、占位符），不能写需要读的信息 |
| `t.accent` | 唯一强调色：文字操作、当前位置、今天 |
| `t.fill` / `t.onAccent` | 实心的强调色底（主按钮、选中的日子）和它上面的字 |
| `t.cell` / `t.pick` / `t.picked` | 表单格子的底 / 选中项的底 / 选中项的字 |
| `t.income` | 收入 |
| `t.danger` | 删除、撤销、超预算、错误 |
| `t.accentWash()` 等 | 对应颜色的浅底 |

数字和拉丁字母是 Barlow，中文是思源黑体，三个字重 400 / 500 / 600。中文的 500 和 600 只收了常用字，少见的字自动用常规体。

字体：`FlowText.figure`（顶部大数字）、`bill / figureRow / day`（流水的标题、金额、几号）、`hero / heroWide / heroSmall`（其他页面的大数字）、`entry`（记账金额）、`lead / leadSmall`（引导标题）、`title / titleWide`（顶栏）、`section`（小节标题）、`body / bodyStrong`、`amount`（列表金额，等宽数字）、`caption / captionSmall`、`label`（“12月支出”这类小标签）、`tag`、`key`。用法：`FlowText.body.copyWith(color: t.ink2)`。

**支出不用红色**：支出 `t.ink`，流水里不带符号（`MoneyFormat.listed`），其他地方带“−”；收入 `t.income` + “+”，退款 `t.ink2` + “退款”标签。

## 三、组件清单

| 组件 | 什么时候用 |
|---|---|
| `FtTopPage` | **新页面都用它**：顶部的蓝里依次是标题、`FtTopFigure`、一张图、一排选项，下面是正文，底部可放 `FtActionBar`。往下滚时数字和图先退走。长列表用 `slivers`。在正文里点了一项而变化在图里时，调 `FtTopPage.toTop` |
| `FtBlock` / `FtRuled` | 正文里的一段：名字、右边一句说明或操作、细线、内容；`FtRuled` 只有标题那一行 |
| `FtSplit` | 宽屏并排几栏，手机依次往下 |
| `FtPad` | 正文里按页面边距留白；放进 `FtSplit` 里是 0。不要用页面自己的 context 去取 `ftPagePadding` |
| `FtLine` | 名字、小字、金额一行；`expanded` 给出后带展开箭头，配 `FtMore` 就地展开 |
| `FtCrop` | 拖动、放大照片，圈住要的那一块；`FtCropController.cut` 取出正方形图片 |
| `FtMore` + `FtBoard` + `FtDoing` | 就地展开的一块、浅底的板、一排操作 |
| `FtTiles` + `FtTile` | 两格一行的入口，写着现在的样子；`lead` 占一整行 |
| `FtBand` + `FtBandPart` | 顶部的占比带，点一段看一类 |
| `FtRiver` + `FtRiverPart` | 顶部的一股水分成几股：总数由哪些部分组成。点一股选中它；`onBack` 给出后左上角有“全部” |
| `FtColumns` + `FtColumn` | 顶部的柱子：谁付了多少，一人一根。人物用 `FtFill.outline`，没写是谁的用 `FtFill.hatched`；金额隐藏时每根一样高 |
| `FtFaces` + `FtFacing` | 顶部的一排人：头像在上名字在下。给 `onSelected` 就能点一个只看这个人 |
| `FtFillPainter` + `FtFill` | 图上一块的四种填法：实心、浅一层、只描边、斜纹。`FtBand`、`FtColumns` 都用它 |
| `FtBeat` + `FtBeatRow` | 顶部的节奏图：花一次落一个点。左右拖着看某一天，点名字只看那一类 |
| `FtStairs` + `FtStair` | 顶部的台阶：从上一段的总数一级一级走到这一段。级数不超过 `FtStairs.most`，多的由页面合成一级 |
| `FtCups` + `FtCup` | 顶部的一排杯子：杯口是上限，水面是用了多少，虚线是按日子该到哪儿；几本账并排时没有总数，给 `lead: false` |
| `FtLimit` | 正文里的上限尺子，拖着改，松手（`onDone`）才保存；`least`、`most` 是两头能到哪儿 |
| `FtWords` + `FtWord` | 正文里的字墙：买了哪些东西，花得越多字越大；金额隐藏时给 `flat` |
| `FtDotStrip` | 一行里的小点：这样东西都在哪天花的 |
| `FtWeekBars` | 正文里的七根柱子：周几花得多 |
| `FtMonthTable` | 正文里几个月并排的表，点月份或分类 |
| `FtMiniBand` | 正文里的细占比带 |
| `FtStems` | 顶部的细柱：账都在哪些日子；给出 `range` 后拖两头选一段时间 |
| `FtWave` | 顶部有涨有落的线（余额），拖到哪天停在哪天；累计用 `FtTrace` |
| `FtLamps` + `FtLamp` | 顶部的一排灯：哪些能做；给出 `onToggle` 后可以开关 |
| `FtShelf` + `FtSpine` | 顶部的书架：账本或一起记的人，越厚记得越多 |
| `FtSweep` | 登录和锁屏上那条线，不代表数字 |
| `FtSearchField` / `FtSelectionBar` | 搜索框（放 `FtTopPage.bar`）/ 选中几笔后底部的操作条 |
| `FtNotice` | 一件事和对它的回答：“阿宁想请一个人加入”　同意　不同意；收起来的人、邀请列表也用它 |
| `FtWay` | 几种做法选一种，每种有一句说明，选中的可以再展开一小段（退出时账怎么办） |
| `FtQr` | 二维码，深色下也是白底黑格 |
| `FtOptionItem<T>` | 设置行右边直接放两三个短选项；选项多或字长用 `FtChoiceItem` |
| `FtDayPick` | 一到三十一日里选一天 |
| `FtSecret` | 只给看一次的内容加“复制”：邀请码、密钥 |
| `FtVersus` + `FtVersusSide` | 同一笔账的两个样子并排，点一边留一边 |
| `FtSample` | 显示设置旁边的样子 |
| `FtFoot` | 一页最后的说明小字 |
| `FtDock` / `FtTopLine` / `FtTopRow` | 电脑的浮动导航、它旁边那行字、顶栏那一行；只由应用外壳和 `FtTopPage` 使用 |
| `FtPage` | 还没换成 `FtTopPage` 的二级页面：顶栏 + 可滚动内容 + 可选底部操作栏 |
| `FtTopBar` | 自己搭 `Scaffold` 时的顶栏；`actions` 放 `IconButton` |
| `FtReadable` | 宽屏时把一块内容限宽居中；主导航里的页面给 `FtTopBar` 同样的 `maxWidth`，标题才和正文对齐 |
| `FtTopArea` + `FtTopFigure` | 顶部的蓝色块和里面那句“花了 5,483.80”；放在里面的图标、选项自动变白字。换分类或月份时给出新的 `turn`，数字会数过去；手指沿线走时不要换 |
| `FtTrace` + `FtTraceData` | 累计走势线：本期粗线、上期细线、预算线；可拖动、悬停、左右键和读屏操作，`describe` 说出某一格的内容。`id` 换了从头走一遍（换月份），不换就变形过去（换分类） |
| `FtSwap` | 换一批内容（如换分类后的账单）：旧的先淡下去、换成新的再亮起来，中间不留白；`onSwap` 里滚回顶部 |
| `FtOptions<T>` + `FtOption<T>` | 一排文字选项，当前项下面垫着水滴：分类、支出/收入/转账、电脑主导航。按住时玻璃滑到手指下面并跟着走，松开才切换 |
| `FtDrop` + `FtDropSpot` | 自己排版时用的水滴；一般直接用 `FtOptions`。给出 `onSelected` 才能按住滑动，选项自己的 `onTap` 要保留；不在页面底色上时给出 `ground` |
| `FtDropFace` | 水滴停着时的画法，只给组件库自己用 |
| `FtNavBar` + `FtNavItem` + `FtNavShift` | 手机底部导航和切换时的页面轻移；只在应用外壳用一次 |
| `FtMenuButton` / `showFtMenu` | “更多”菜单和右键菜单；菜单项仍用 `PopupMenuItem` |
| `FtGlass` + `FtGlassSource` + `FtGlassLink` | 玻璃底板和它背后的画面，见 4.8 |
| `FtGlassHost` / `FtGlassTransitions` | 应用根部和主题里各放一个，页面不用管 |
| `FtHeroBlock` + `FtHeroNumber` + `FtKeyValues` + `FtMeter` | 旧页面顶部的大数字区，新页面不用 |
| `FtLabel` | 大数字上方的小标签 |
| `FtDayBlock` + `FtBillLine` | 流水：左边几号，右边那天的几笔，每笔一行；`dense` 是电脑三栏的紧凑排法。高度用各自的 `heightOf` 算，跟着系统字号变。`faint` 写淡，只有一个意思：不算进上面那个数；`hollow` 是空心数字，只给退出的人留下的快照用 |
| `FtAsks` + `FtAsk` | 列表最上面等人看一眼的几件事：一句话、一个数，点开就地处理或去别处。不理它也不影响别的，所以不用颜色吓人 |
| `FtAskRow` + `FtAnswer` | `FtAsk` 展开后的一笔账，和它下面的回答“没错”“不是我付的”。`FtAnswer` 也用在别的“同意 / 不同意”上 |
| `FtFace` | 一个人的圆：有照片放照片，没有就画一笔由编号决定的手写线，同一个人在哪儿都一样。`.person` 是没有账号的人物，只描圈；`.blank` 是没写是谁。读屏不念，名字要写在旁边 |
| `FtDayHeader` | 其他列表的分组头（日、月） |
| `FtLedgerRow` + `FtGlyph` + `FtAmount` | 账单行、导入预览行、任何“左字标 / 中标题 / 右金额”的行 |
| `FtSectionHeader` | 小节标题，右侧可放说明或“全部统计”这类文字操作 |
| `FtGroup` + `FtListItem` | 设置页、菜单列表；`feature: true` 是大行主入口 |
| `FtColorSwatch` | 账本与标签的用户颜色，提供标准色表与选择标记 |
| `FtSwitchItem` | 设置里的开关行（整行可点） |
| `FtChoiceItem<T>` | 代替下拉框的单选行：右侧显示当前值，点按弹出选择层 |
| `FtButton` / `.quiet` / `.text` / `.danger` | 按钮；`busy: true` 显示转圈，`expand: true` 占满宽 |
| `FtTextAction` | 强调色小文字操作 |
| `FtSegmented<T>` | 二到四选一（月/年、支出/收入），样子和手感同 `FtOptions` |
| `FtFilterChip` + `FtChipRow` | 列表上方的筛选（带计数） |
| `FtCell` | 表单的一格：上面写名字，下面写现在的值，点开去改；`locked` 是这一格归别人管，变灰、点不动 |
| `FtChoiceCell<T>` | 占满一行的格子：名字在左，右边几个常用的直接点，其余的点“更多”去选。用于“谁付的” |
| `FtInputCell` | 直接打字的一格（备注、桌面上的金额）；`lines` 大于 1 时回车换行，Ctrl+回车触发 `onSubmit` |
| `FtChoice` | 可以点选的小块（小类、标签、常记） |
| `FtKeypad` | 手机的数字键盘：`done` 是右下角按钮的字，`again` 为 null 时不显示“再记” |
| `FtPlate` | 电脑上浮着的板（记一笔、选择板）：开玻璃时是玻璃，关掉是纸面；里面的格子会自己换底色 |
| `FtPillButton` | 一行轻量选项按钮 |
| `FtNoteField` | 可以换行的备注：回车换行，一到五行，Ctrl+回车触发 `onSubmit` |
| `FtTagChip` | 用户标签：颜色圆点 + 名称；`selected` 带“×”，`create` 是“＋标签 / 新建” |
| `FtConditionChip` | 搜索条件：点文字改回普通词，点“×”去掉 |
| `FtTag` | 小标签：同名 / 将新建（`FtTagTone.accent`）/ 退款 / 有冲突（`danger`） |
| `FtRankItem` | 分类排行行 |
| `FtBarChart` + `FtBar` | 每日 / 每月柱状图（自带提示、截断、键盘） |
| `FtEmpty` | 空状态 |
| `FtBanner` | 页顶提示条（“刚导入 105 笔 · 撤销”） |
| `FtStepBar` | 多步流程进度（导入三步） |
| `FtProgressList` | 后台处理清单 + 细进度条 |
| `FtSyncBadge` | 同步状态圆点 + 文字 |
| `showFtPanel` | 从顶部某个名字下面展开的一块（看哪些账本），点外面收起；里面的内容自己监听数据 |
| `FtBookPick` + `FtBookChoice` + `FtTick` | 勾选账本的清单：点勾是加上或去掉，点名字是只看这一本 |
| `showFtSheet` | 选择器、表单弹层（手机底部弹出，宽屏居中对话框） |
| `FtSheetHeader` / `FtPickItem` / `FtPickGroup` | 弹层里的标题、选项、分组 |
| `showFtConfirm` | **只**用于删除、撤销这类破坏性操作 |
| `showFtToast` | 操作完成提示；可逆操作带 `action: '撤销'` |

## 四、配方

### 4.1 二级页面（设置子页、详情）

```dart
@override
Widget build(BuildContext context) => FtTopPage(
  title: '同步',
  figure: const FtTopFigure(lead: '等着同步', value: '3', unit: '笔', text: '联网后自动传上去'),
  picture: FtStems(slots: days.slots, ticks: days.ticks, label: '哪些日子有账', stems: stems),
  children: [
    FtSplit(columns: [
      [FtBlock('还没传上去的', note: '共 3 笔', children: lines)],
      [const FtBlock('什么时候同步', children: [FtFoot('记的账会在几秒内自动传上去。')])],
    ]),
  ],
);
```

### 4.2 流水和其他账单列表

流水页的一天：

```dart
FtDayBlock(
  day: '25',
  word: '周四',
  children: [
    FtBillLine(
      title: '平安夜晚饭',
      detail: '餐饮',
      amount: MoneyFormat.listed(prefs, money, 'expense'),
      yuan: prefs.hideAmounts ? 0 : 238,   // 决定笔画粗细
      onTap: () => _open(bill),
    ),
  ],
),
```

搜索和导入按月分段，用 `features/shared/month_list.dart` 的 `monthSlivers`。账户、批量操作等旧列表仍用下面这种两行的：

```dart
FtDayHeader(title: '今天', caption: '周日', trailing: '支出 48.00　收入 200.00'),
FtLedgerRow(
  key: ValueKey('bill-${bill.id}'),
  leading: FtGlyph.of(category.name, glyph: category.payload['glyph'] as String?),
  title: category.name,
  subtitle: '早午餐 · 微信零钱',
  trailing: const FtAmount('−48.00'),
  onTap: () => _open(bill),
),
```

搜索结果用 `titleMarks` / `subtitleMarks` 标出命中的文字，`tags` 显示用户标签。带换行的备注先用 `noteLine`（`domain/search/note_text.dart`）取一行，`BillPresentation` 已经这样做。

收入：`FtGlyph(..., tone: FtGlyphTone.income)` + `FtAmount('+200.00', tone: FtTone.income)`。

### 4.3 选择器弹层

```dart
final id = await showFtSheet<String>(context, title: '选择账户', builder: (context) => Column(children: [
  for (final a in accounts)
    FtPickItem(
      leading: FtGlyph.of(a.name, size: FtGlyphSize.small),
      title: a.name,
      selected: a.id == current,
      onTap: () => Navigator.pop(context, a.id),
    ),
]));
```

### 4.4 多步流程底部主按钮

```dart
FtTopPage(
  title: '导入',
  options: steps,
  bottom: FtActionBar(
    button: FtButton('导入 105 笔', expand: true, busy: _busy, onPressed: _apply),
    caption: '导入后随时可以一键撤销',
  ),
  children: [...],
)
```

### 4.5 删除 / 撤销

```dart
if (await showFtConfirm(context,
    title: '撤销这次导入？',
    message: '会删除这次导入的 105 笔账单和新建的分类。',
    confirm: '撤销导入')) { ... }
```

记一笔直接保存。详情页删除一笔先确认，保存和删除完成后都用 `showBillUndo`（`features/shared/bill_undo.dart`）提供短时撤销。不要绕过账务层自己恢复一份副本。日期用 `FtPillButton`，短按弹出常用选项，长按直接打开日历。

### 4.6 设置项

```dart
FtGroup(children: [
  FtChoiceItem<ThemeMode>(
    title: '外观',
    value: prefs.themeMode,
    options: const [(ThemeMode.system, '跟随系统'), (ThemeMode.light, '浅色'), (ThemeMode.dark, '深色')],
    onChanged: (mode) => save(prefs.copyWith(themeMode: mode)),
  ),
  FtSwitchItem(title: '隐藏金额', subtitle: '在汇总与列表中遮盖金额', value: prefs.hideAmounts, onChanged: (v) => ...),
]),
```

不要用 `DropdownButtonFormField` 做设置项；表单里需要内联下拉时才用。

### 4.7 表单输入

记账这类天天用的表单：每一项都是写着名字的格子（`FtCell` / `FtInputCell`），点哪格改哪格，不要让用户学写法，也不要用没有名字的图标。其他表单直接用 `TextField` / `DropdownButtonFormField`，主题已配好（`surface2` 底、无边框、聚焦时强调色描边）。不要再设 `border:` 或 `filled:`。

### 4.8 液态玻璃

默认打开，在“设置 → 质感”里可以关，存在单独的 `app.labs.v1`。关闭时所有组件都是纸面。

- **页面不用写任何玻璃代码**：导航、弹层、菜单、轻提示、走势线上的水滴和 `FtPlate` 会自己切换。
- 只有浮起来的层可以是玻璃；账单、金额、正文和顶部的蓝始终是实的。宽屏的弹窗和提示也保持纸面。
- `context.glass` 是当前模式：`off` 关闭、`frost` 磨砂退路、`liquid` 折射。着色器加载失败或发布版连续掉帧时自动退回磨砂；系统开启高对比度时用实色。
- 玻璃不能放在它自己折射的 `FtGlassSource` 里面。
- `context.glassSteady` 是设置里的“滑过时按钮不变形”，默认开：导航和各种选项的水滴从按钮底下过去，字和加号一个像素都不变；关掉后水滴在按钮上面，经过时会折射。图上的水滴不受它影响：`FtDrop` 里放的是图而不是按钮时写 `picture: true`。
- 可能被悬浮导航盖住的主列表，要把 `MediaQuery.paddingOf(context)` 的下边距加进列表边距。列表里再放 `GridView` 时写 `padding: EdgeInsets.zero`，不然它会把这段边距再加一次。

## 五、禁止事项

- `lib/features/` 里不直接用 `BackdropFilter`、着色器、`PopupMenuButton` 和 `showMenu`。
- `lib/features/` 里不写 `Color(0x…)`、`Colors.xxx`（`Colors.transparent` 除外）、裸数字 `fontSize:`、`BoxShadow`、`LinearGradient`。需要新颜色或字号先在 `flow_tokens.dart` 加令牌，并在设计规范登记。
- 不用 `Card` 包列表；不用 `ListTile` 做账单行（用 `FtBillLine` 或 `FtLedgerRow`）。
- 不在每行重复“待同步”；同步状态只用 `FtSyncBadge` 放在顶栏或侧栏。
- 不在主流程显示错误码、任务 ID、请求 ID。
- 不为纯装饰加动画。

## 六、新页面自查清单

- [ ] 只 import 了 `ui/ui.dart`，没有硬编码颜色、字号、阴影。
- [ ] 每屏只有一个主按钮；破坏性操作才有确认框。
- [ ] 文案没有技术词，按钮写“动作 + 对象”。
- [ ] 手机（390 宽）和宽屏（≥880）都看过；暗色看过。
- [ ] 空、加载、出错三种状态都有。
- [ ] `flutter test test/ui` 通过。

## 七、扩展组件

新增通用组件放进 `lib/ui/ft_*.dart` 并从 `ui.dart` 导出；在本文件组件清单加一行；在 `lib/ui/gallery/ui_gallery_page.dart` 加一个示例；在 `test/ui/` 加一个最小 widget 测试。只被一个页面用的小部件留在该页面文件里。
