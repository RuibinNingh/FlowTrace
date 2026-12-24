# 流迹 UI 组件库（`lib/ui/`）

这是客户端界面的**唯一样式来源**。做任何页面或控件之前先读完这一页（约 5 分钟），照着“配方”拼，不需要自己设计。

- 设计依据：[UI 设计规范](../../../../AI/plans/ux-overhaul/design-spec.md)（「纸面账页」）。
- 可点击参考：[示例 v1](../../../../AI/plans/ux-overhaul/prototype/index.html)，浏览器直接打开。
- 组件实物：应用内“我的 → 帮助与反馈 → 界面组件”（路由 `/ui-gallery`），亮暗色都能看。
- 守门测试：`test/ui/ui_guardrails_test.dart` 会拦住在 `lib/features/` 里新增的硬编码颜色和字号。

## 一、五条规矩

1. **一屏一个大数字**：用 `FtHeroNumber`，其余信息退到第二层级。
2. **细线代替卡片**：列表直接铺在底色上，用 `FtDayHeader`、`FtLedgerRow`、`FtGroup` 的细线分隔。不要用 `Card` 包列表，不要加阴影。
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
| `t.ground` | 页面底色 |
| `t.surface` | 弹层、键盘、对话框 |
| `t.surface2` | 字标底、分段底、浅按钮、按下态 |
| `t.line` / `t.lineStrong` | 1px 细线 / 拖动条、虚线框 |
| `t.ink` | 主文字、支出金额、柱子 |
| `t.ink2` | 次要文字（可读，对比度 ≥ 4.5） |
| `t.ink3` | **只作装饰**（箭头、占位符），不能写需要读的信息 |
| `t.accent` / `t.onAccent` | 唯一强调色：主按钮、当前位置、今天 |
| `t.income` | 收入 |
| `t.danger` | 删除、撤销、超预算、错误 |
| `t.accentWash()` 等 | 对应颜色的浅底 |

字体：`FlowText.hero / heroWide / heroSmall`（大数字）、`entry`（记账金额）、`lead / leadSmall`（引导标题）、`title / titleWide`（顶栏）、`section`（小节标题）、`body / bodyStrong`、`amount`（列表金额，等宽数字）、`caption / captionSmall`、`label`（“12月支出”这类小标签）、`tag`、`key`。用法：`FlowText.body.copyWith(color: t.ink2)`。

**支出不用红色**：支出 `t.ink` + “−”，收入 `t.income` + “+”，退款 `t.ink2` + “退款”标签。

## 三、组件清单

| 组件 | 什么时候用 |
|---|---|
| `FtPage` | 所有二级页面：顶栏 + 可滚动内容（宽屏自动居中限宽）+ 可选底部操作栏 |
| `FtTopBar` | 自己搭 `Scaffold` 时的顶栏；`actions` 放 `IconButton` |
| `FtReadable` | 宽屏时把一块内容限宽居中 |
| `FtBarLayout` | 顶栏 + 列表的主页面（流水、统计）：平时上下排，宽屏开玻璃时顶栏悬浮 |
| `FtNavBar` + `FtNavItem` + `FtNavShift` | 手机底部导航和切换时的页面轻移；只在应用外壳用一次 |
| `FtMenuButton` / `showFtMenu` | “更多”菜单和右键菜单；菜单项仍用 `PopupMenuItem` |
| `FtGlass` + `FtGlassSource` + `FtGlassLink` | 玻璃底板和它背后的画面，见 4.8 |
| `FtGlassHost` / `FtGlassTransitions` | 应用根部和主题里各放一个，页面不用管 |
| `FtHeroBlock` + `FtHeroNumber` + `FtKeyValues` + `FtMeter` | 页面顶部的大数字区 |
| `FtLabel` | 大数字上方的小标签 |
| `FtDayHeader` | 列表分组头（日、月） |
| `FtLedgerRow` + `FtGlyph` + `FtAmount` | 账单行、导入预览行、任何“左字标 / 中标题 / 右金额”的行 |
| `FtSectionHeader` | 小节标题，右侧可放说明或“全部统计”这类文字操作 |
| `FtGroup` + `FtListItem` | 设置页、菜单列表；`feature: true` 是大行主入口 |
| `FtColorSwatch` | 账本与标签的用户颜色，提供标准色表与选择标记 |
| `FtSwitchItem` | 设置里的开关行（整行可点） |
| `FtChoiceItem<T>` | 代替下拉框的单选行：右侧显示当前值，点按弹出选择层 |
| `FtButton` / `.quiet` / `.text` / `.danger` | 按钮；`busy: true` 显示转圈，`expand: true` 占满宽 |
| `FtTextAction` | 强调色小文字操作 |
| `FtSegmented<T>` | 二到四选一（月/年、支出/收入/转账） |
| `FtFilterChip` + `FtChipRow` | 列表上方的筛选（带计数） |
| `FtPillButton` | 一行轻量选项按钮（日期、账户、更多） |
| `FtNoteField` | 可以换行的备注：回车换行，一到五行，Ctrl+回车触发 `onSubmit` |
| `FtTagChip` | 用户标签：颜色圆点 + 名称；`selected` 带“×”，`create` 是“＋标签 / 新建” |
| `FtCopyField` | 只读内容加“复制”：地址、密钥 |
| `FtConditionChip` | 搜索条件：点文字改回普通词，点“×”去掉 |
| `FtTag` | 小标签：同名 / 将新建（`FtTagTone.accent`）/ 退款 / 有冲突（`danger`） |
| `FtRankItem` | 分类排行行 |
| `FtBarChart` + `FtBar` | 每日 / 每月柱状图（自带提示、截断、键盘） |
| `FtEmpty` | 空状态 |
| `FtBanner` | 页顶提示条（“刚导入 105 笔 · 撤销”） |
| `FtStepBar` | 多步流程进度（导入三步） |
| `FtProgressList` | 后台处理清单 + 细进度条 |
| `FtSyncBadge` | 同步状态圆点 + 文字 |
| `showFtSheet` | 选择器、表单弹层（手机底部弹出，宽屏居中对话框） |
| `FtSheetHeader` / `FtPickItem` / `FtPickGroup` | 弹层里的标题、选项、分组 |
| `showFtConfirm` | **只**用于删除、撤销这类破坏性操作 |
| `showFtToast` | 操作完成提示；可逆操作带 `action: '撤销'` |

## 四、配方

### 4.1 二级页面（设置子页、详情）

```dart
@override
Widget build(BuildContext context) => FtPage(
  title: '同步与备份',
  actions: [IconButton(tooltip: '刷新', onPressed: _refresh, icon: const Icon(Icons.refresh_rounded))],
  children: [
    FtHeroBlock(children: [FtHeroNumber(label: '待同步', value: '3', suffix: ' 笔')]),
    const FtSectionHeader('最近'),
    FtGroup(children: [
      FtListItem(title: '立即同步', subtitle: '通常会自动进行', onTap: _sync),
      FtListItem(title: '从服务器恢复', danger: true, onTap: _restore),
    ]),
  ],
);
```

### 4.2 账单列表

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
FtPage(
  title: '从钱迹导入',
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

直接用 `TextField` / `DropdownButtonFormField`，主题已配好（`surface2` 底、无边框、聚焦时强调色描边）。不要再设 `border:` 或 `filled:`。

### 4.8 液态玻璃（测试版）

开关在“设置 → 实验室”，三端默认关闭，存在单独的 `app.labs.v1`。关闭时所有组件都走原来的纸面代码。

- **页面不用写任何玻璃代码**：导航、工具条、弹层、菜单、轻提示的共享组件会自己切换。
- 只有浮起来的层可以是玻璃；账单、金额、正文始终是纸面。宽屏的弹窗、记一笔和提示也保持纸面。
- `context.glass` 是当前模式：`off` 关闭、`frost` 磨砂退路、`liquid` 折射。着色器加载失败或发布版连续掉帧时自动退回磨砂；系统开启高对比度时用实色。
- 玻璃不能放在它自己折射的 `FtGlassSource` 里面。
- 可能被悬浮导航或工具条盖住的主列表，要把 `MediaQuery.paddingOf(context)` 的上、下边距加进列表边距。

## 五、禁止事项

- `lib/features/` 里不直接用 `BackdropFilter`、着色器、`PopupMenuButton` 和 `showMenu`。
- `lib/features/` 里不写 `Color(0x…)`、`Colors.xxx`（`Colors.transparent` 除外）、裸数字 `fontSize:`、`BoxShadow`、`LinearGradient`。需要新颜色或字号先在 `flow_tokens.dart` 加令牌，并在设计规范登记。
- 不用 `Card` 包列表；不用 `ListTile` 做账单行（用 `FtLedgerRow`）。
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
