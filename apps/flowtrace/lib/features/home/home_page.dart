import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';
import '../assets/assets_page.dart';
import '../drafts/drafts_page.dart';
import '../entry/entry_page.dart';
import '../management/management_page.dart';
import '../search/search_page.dart';
import '../statistics/statistics_page.dart';
import '../transactions/bill_detail_page.dart';
import 'home_ledger_tab.dart';
import 'me_page.dart';

enum HomeTab { ledger, stats, assets, me }

/// 应用外壳：手机底部五项导航（流水 / 统计 / ＋ / 资产 / 我的），
/// 宽屏（≥880）左侧 232px 侧栏。账本数据只在这里订阅一次。
class HomePage extends StatefulWidget {
  const HomePage({
    required this.app,
    required this.space,
    this.clock,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final DateTime Function()? clock;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Stream<LedgerView> _stream;
  String? _bookId;
  DateTime _month = DateTime.now();
  String? _periodBook;
  bool _explicitDateSelection = false;
  late final bool _quickEntryRequested;
  bool _quickEntryConsumed = false, _quickEntryQueued = false;
  bool _selectionReady = false, _selectionChanged = false;
  LedgerView? _quickEntryView;
  HomeTab _tab = HomeTab.ledger;
  int _statsTab = 0;
  Set<String>? _knownBills;
  Set<String> _freshBills = const {};
  (int, bool)? _observed;

  AppPreferences get _preferences => widget.app.preferences.value;
  bool get _current =>
      widget.app.space?.id == widget.space.id && !widget.app.switchingSpace;

  @override
  void initState() {
    super.initState();
    _quickEntryRequested = _preferences.quickEntry;
    widget.app.protection.addListener(_protectionChanged);
    _stream = widget.app.ledger.watch(widget.space);
    _loadSelection();
  }

  @override
  void dispose() {
    widget.app.protection.removeListener(_protectionChanged);
    super.dispose();
  }

  // ------------------------------------------------------------ 账本选择

  Future<void> _loadSelection() async {
    try {
      final selected = await widget.app.repository.readSetting(
        'ledger.selected-book.${widget.space.id}',
      );
      if (mounted && _current) {
        setState(() {
          if (!_selectionChanged) _bookId = selected;
          _selectionReady = true;
        });
      }
    } catch (_) {
      // A failed selection read must not navigate into a guessed book.
      _quickEntryConsumed = true;
    }
  }

  Future<void> _select(String id) async {
    if (!_current) return;
    setState(() {
      _selectionChanged = true;
      _selectionReady = true;
      _bookId = id;
      _explicitDateSelection = false;
    });
    await widget.app.repository.writeSetting(
      'ledger.selected-book.${widget.space.id}',
      id,
    );
  }

  Future<void> _pickBook(LedgerView view) => showFtSheet<void>(
    context,
    title: '切换账本',
    builder: (sheet) => Column(
      children: [
        for (final book in view.books)
          FtPickItem(
            key: ValueKey('pick-book-${book.id}'),
            leading: FtGlyph.of(book.name, size: FtGlyphSize.small),
            title: book.name,
            subtitle: book.effectiveArchived ? '已归档' : null,
            selected: book.id == _bookId,
            onTap: () {
              Navigator.pop(sheet);
              _select(book.id);
            },
          ),
        FtPickItem(
          title: '管理账本、分类与标签',
          onTap: () {
            Navigator.pop(sheet);
            _manage();
          },
        ),
      ],
    ),
  );

  // ------------------------------------------------------------ 快速记账

  void _protectionChanged() {
    final view = _quickEntryView;
    if (mounted && view != null) _scheduleQuickEntry(view);
  }

  void _scheduleQuickEntry(LedgerView view) {
    if (!_quickEntryRequested ||
        _quickEntryConsumed ||
        _quickEntryQueued ||
        !_selectionReady ||
        !_current ||
        !mounted) {
      return;
    }
    final protection = widget.app.protection;
    if (!protection.ready ||
        protection.locked ||
        protection.busy ||
        widget.app.preparingUpdate ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final selected = _bookId;
    if (selected == null ||
        !view.canCreate('bill', selected) ||
        view.find('book', selected)?.effectiveArchived != false) {
      return;
    }
    _quickEntryQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _quickEntryQueued = false;
      if (!mounted ||
          !_current ||
          _quickEntryConsumed ||
          _bookId != selected ||
          widget.app.preparingUpdate ||
          !protection.ready ||
          protection.locked ||
          protection.busy ||
          ModalRoute.of(context)?.isCurrent != true ||
          _quickEntryView?.find('book', selected)?.effectiveArchived != false ||
          _quickEntryView?.canCreate('bill', selected) != true) {
        return;
      }
      _entry();
    });
  }

  // ------------------------------------------------------------ 导航

  Future<void> _search({String? day}) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => SearchPage(
        app: widget.app,
        space: widget.space,
        initialBookId: _bookId,
        initialFilter: day == null
            ? null
            : BillFilter(
                bookIds: {_bookId!},
                fromDate: day,
                endDateExclusive: day == '9999-12-31'
                    ? null
                    : isoBusinessDate(
                        businessDate(day).add(const Duration(days: 1)),
                      ),
              ),
      ),
    ),
  );

  Future<void> _manage() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ManagementPage(
          supportsGlyph:
              widget.app.identity?.serverIdentity?.supports(
                'category-glyph-v1',
              ) ??
              false,
          repository: widget.app.ledger,
          space: widget.space,
          initialBookId: _bookId,
          isCurrent: () => _current,
          sessionChanges: widget.app,
          onBookSelected: _select,
        ),
      ),
    );
  }

  void _openStats([int tab = 0]) {
    if (_bookId == null || !_current) return;
    setState(() {
      _statsTab = tab;
      _tab = HomeTab.stats;
    });
  }

  Future<void> _entry({LedgerEntity? existing, LedgerDraft? draft}) async {
    final id =
        draft?.bookId ?? _bookId ?? _quickEntryView?.books.firstOrNull?.id;
    if (id == null || !_current) return;
    _quickEntryConsumed = true;
    await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => EntryPage(
          app: widget.app,
          space: widget.space,
          bookId: id,
          existing: existing,
          draft: draft,
        ),
      ),
    );
  }

  Future<void> _import() async {
    if (widget.app.identity == null) return;
    await Navigator.pushNamed(context, '/data-tools');
  }

  Future<void> _notes() => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => DraftsPage(controller: widget.app)),
  );

  Future<void> _drafts() => showFtSheet<void>(
    context,
    title: '没记完的账单',
    scrollable: false,
    builder: (sheetContext) => AnimatedBuilder(
      animation: widget.app,
      builder: (context, _) {
        if (!_current) {
          return const FtEmpty(title: '账号已切换');
        }
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * .6,
          child: StreamBuilder<List<LedgerDraft>>(
            stream: widget.app.ledger.watchDrafts(widget.space),
            builder: (context, snapshot) {
              final drafts = snapshot.data ?? <LedgerDraft>[];
              if (snapshot.data?.isEmpty == true) {
                return const FtEmpty(
                  title: '没有没记完的账单',
                  message: '记一笔时中途离开，内容会自动保存在这里。',
                );
              }
              return ListView(
                children: [
                  for (final draft in drafts)
                    FtLedgerRow(
                      key: ValueKey('draft-${draft.id}'),
                      title:
                          noteLine(
                            draft.payload['note'] as String? ?? '',
                          ).isEmpty
                          ? '没记完的账单'
                          : noteLine(draft.payload['note']! as String),
                      subtitle:
                          '${draft.payload['business_date'] ?? ''} · ${_preferences.hideAmounts ? '金额已隐藏' : draft.ui['expression'] ?? ''}',
                      onTap: () async {
                        Navigator.pop(sheetContext);
                        await _entry(draft: draft);
                      },
                      trailing: IconButton(
                        tooltip: '删除草稿',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          final yes = await showFtConfirm(
                            context,
                            title: '删除这条草稿？',
                            message: '已选择的图片仍保存在本机。',
                            confirm: '删除',
                          );
                          if (yes && _current) {
                            await widget.app.ledger.deleteDraft(
                              widget.space,
                              draft.id,
                            );
                          }
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  );

  Future<void> _detail(LedgerEntity entity) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => BillDetailPage(
        app: widget.app,
        space: widget.space,
        entityId: entity.id,
      ),
    ),
  );

  Future<void> _pickPeriod() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (selected != null && mounted && _current) {
      setState(() {
        _month = selected;
        _explicitDateSelection = true;
      });
    }
  }

  Future<void> _billMenu(LedgerEntity bill, Offset position) async {
    final box = Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 1, 1),
        Offset.zero & box.size,
      ),
      items: const [
        PopupMenuItem(value: 'detail', child: Text('打开账单详情')),
        PopupMenuItem(value: 'day', child: Text('查看当天流水')),
      ],
    );
    if (!mounted || !_current) return;
    if (action == 'detail') await _detail(bill);
    if (action == 'day') {
      await _search(day: bill.payload['business_date'] as String);
    }
  }

  // ------------------------------------------------------------ 数据观察

  void _observe(LedgerView view) {
    final key = (view.pendingCount, view.syncStatus == 'active');
    if (_observed != key) {
      _observed = key;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_current) return;
        widget.app.autoSync.observe(
          pendingCount: view.pendingCount,
          active: view.syncStatus == 'active',
        );
      });
    }
    final ids = {for (final bill in view.bills) bill.id};
    final known = _knownBills;
    _freshBills = known == null ? const {} : ids.difference(known);
    _knownBills = ids;
  }

  String _today(LedgerEntity book) => instantBusinessDate(
    (widget.clock?.call() ?? DateTime.now()).toUtc().toIso8601String(),
    book.payload['timezone'] as String,
  );

  // ------------------------------------------------------------ 构建

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (!_current) {
        return const Scaffold(body: Center(child: Text('正在切换账号…')));
      }
      return StreamBuilder<LedgerView>(
        stream: _stream,
        builder: (context, snapshot) {
          final view = snapshot.data;
          _quickEntryView = view;
          if (view != null) _observe(view);
          final selectedBook = _bookId == null
              ? view?.books.firstOrNull
              : view?.find('book', _bookId!);
          if (selectedBook != null &&
              (!_explicitDateSelection || _periodBook != selectedBook.id)) {
            _month = businessDate(_today(selectedBook));
            _periodBook = selectedBook.id;
          }
          final wide = FlowLayout.isWide(context);
          final canEntry =
              view != null &&
              selectedBook != null &&
              view.canCreate('bill', selectedBook.id);
          return CallbackShortcuts(
            bindings: {
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
                alt: true,
              ): () {
                if (_current && canEntry) _entry();
              },
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
                alt: true,
              ): () {
                if (_current) _search();
              },
              const SingleActivator(
                LogicalKeyboardKey.comma,
                control: true,
              ): () {
                if (_current) Navigator.pushNamed(context, '/settings');
              },
            },
            child: FocusTraversalGroup(
              child: Focus(
                autofocus: true,
                child: Scaffold(
                  body: snapshot.hasError
                      ? const FtEmpty(
                          title: '本机账本读取失败',
                          message: '请重新打开应用；本机记录没有被改动。',
                        )
                      : view == null
                      ? const Center(child: CircularProgressIndicator())
                      : wide
                      ? Row(
                          key: const Key('home-desktop-shell'),
                          children: [
                            _Sidebar(
                              tab: _tab,
                              book: selectedBook,
                              canEntry: canEntry,
                              importEnabled: widget.app.identity != null,
                              onTab: (tab) => setState(() => _tab = tab),
                              onEntry: () => _entry(),
                              onImport: _import,
                              onPickBook: () => _pickBook(view),
                              badge: ListenableBuilder(
                                listenable: widget.app.autoSync,
                                builder: (context, _) =>
                                    syncBadge(context, widget.app),
                              ),
                            ),
                            VerticalDivider(width: 1, color: context.ft.line),
                            Expanded(child: _content(view, selectedBook)),
                          ],
                        )
                      : SafeArea(
                          bottom: false,
                          child: _content(view, selectedBook),
                        ),
                  bottomNavigationBar: wide || view == null
                      ? null
                      : _BottomNav(
                          tab: _tab,
                          canEntry: canEntry,
                          onTab: (tab) => setState(() => _tab = tab),
                          onEntry: () => _entry(),
                        ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Widget _content(LedgerView view, LedgerEntity? book) {
    if (_tab == HomeTab.me) {
      return MePage(
        app: widget.app,
        space: widget.space,
        view: view,
        book: book,
        onPickBook: () => _pickBook(view),
        onManage: _manage,
        onDrafts: _drafts,
        onNotes: _notes,
        onBudget: () => _openStats(2),
      );
    }
    if (book == null) {
      return Column(
        children: [
          const FtTopBar(title: '流迹', back: false),
          Expanded(
            child: ListView(
              children: [
                FtEmpty(
                  actionKey: const Key('home-create-book'),
                  title: view.books.isEmpty ? '从一本账本开始' : '请选择可访问的账本',
                  message: '先创建账本和分类，再记下第一笔收支。',
                  action: '创建或选择账本',
                  onAction: _manage,
                ),
              ],
            ),
          ),
        ],
      );
    }
    _bookId = book.id;
    _scheduleQuickEntry(view);
    final badge = ListenableBuilder(
      listenable: widget.app.autoSync,
      builder: (context, _) => syncBadge(context, widget.app),
    );
    return switch (_tab) {
      HomeTab.ledger => HomeLedgerTab(
        key: ValueKey('ledger-${book.id}'),
        app: widget.app,
        space: widget.space,
        view: view,
        book: book,
        today: _today(book),
        month: _month,
        onMonthChanged: (month) => setState(() {
          _month = month;
          _explicitDateSelection = true;
        }),
        onPickPeriod: _pickPeriod,
        onEntry: view.canCreate('bill', book.id) ? () => _entry() : null,
        onDetail: _detail,
        onSearch: _search,
        onOpenStats: _openStats,
        onBillMenu: _billMenu,
        onImport: widget.app.identity == null ? null : _import,
        syncBadge: badge,
        freshIds: _freshBills,
      ),
      HomeTab.stats => StatisticsPage(
        key: ValueKey('stats-${book.id}-$_statsTab'),
        app: widget.app,
        space: widget.space,
        bookId: book.id,
        initialDate: isoBusinessDate(_month),
        initialTab: _statsTab,
      ),
      HomeTab.assets =>
        _preferences.assetsEnabled
            ? AssetsPage(app: widget.app, space: widget.space)
            : Column(
                children: [
                  const FtTopBar(title: '资产', back: false),
                  Expanded(
                    child: ListView(
                      children: [
                        FtEmpty(
                          title: '资产功能还没打开',
                          message: '在“设置 → 功能”里打开资金账户后，这里会显示净资产和各账户余额。',
                          action: '去设置',
                          onAction: () =>
                              Navigator.pushNamed(context, '/settings'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      HomeTab.me => const SizedBox.shrink(),
    };
  }
}

/// 手机底部导航：文字 + 当前项下方强调色圆点，中间是记一笔。
class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.tab,
    required this.canEntry,
    required this.onTab,
    required this.onEntry,
  });
  final HomeTab tab;
  final bool canEntry;
  final ValueChanged<HomeTab> onTab;
  final VoidCallback onEntry;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget item(HomeTab value, String label, {Key? key}) {
      final active = value == tab;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            key: key,
            onTap: () => onTab(value),
            child: SizedBox(
              height: 60,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    label,
                    style: FlowText.caption.copyWith(
                      color: active ? t.ink : t.ink2,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (active)
                    Positioned(
                      bottom: 10,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: FlowMotion.of(context, FlowMotion.base),
                        curve: FlowMotion.ease,
                        builder: (context, v, child) =>
                            Transform.scale(scale: v, child: child),
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: t.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.ground,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              item(HomeTab.ledger, '流水'),
              item(HomeTab.stats, '统计', key: const Key('open-statistics')),
              Expanded(
                child: Center(
                  child: Tooltip(
                    message: '记一笔（Ctrl+Alt+N）',
                    child: Material(
                      color: canEntry ? t.accent : t.surface2,
                      borderRadius: BorderRadius.circular(FlowRadius.fab),
                      child: InkWell(
                        key: const Key('new-entry'),
                        borderRadius: BorderRadius.circular(FlowRadius.fab),
                        onTap: canEntry ? onEntry : null,
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Icon(
                            Icons.add_rounded,
                            semanticLabel: '记一笔',
                            color: canEntry ? t.onAccent : t.ink3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              item(HomeTab.assets, '资产'),
              item(HomeTab.me, '我的'),
            ],
          ),
        ),
      ),
    );
  }
}

/// 宽屏侧栏：Logo、记一笔、主导航、工具，底部同步状态和当前账本。
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.tab,
    required this.book,
    required this.canEntry,
    required this.importEnabled,
    required this.onTab,
    required this.onEntry,
    required this.onImport,
    required this.onPickBook,
    required this.badge,
  });
  final HomeTab tab;
  final LedgerEntity? book;
  final bool canEntry, importEnabled;
  final ValueChanged<HomeTab> onTab;
  final VoidCallback onEntry, onImport, onPickBook;
  final Widget badge;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget item(String label, bool active, VoidCallback onTap, {Key? key}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Semantics(
            selected: active,
            button: true,
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(FlowRadius.segment + 1),
              onTap: onTap,
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: active ? t.surface2 : null,
                  borderRadius: BorderRadius.circular(FlowRadius.segment + 1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: FlowText.bodySmall.copyWith(
                          color: active ? t.ink : t.ink2,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (active)
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: t.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
    return SizedBox(
      width: FlowLayout.sidebar,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 22),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(FlowRadius.segment),
                      child: Image.asset(
                        'assets/branding/flowtrace-icon.png',
                        width: 28,
                        height: 28,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '流迹',
                      style: FlowText.title.copyWith(
                        color: t.ink,
                        letterSpacing: .7,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                key: const Key('new-entry'),
                onPressed: canEntry ? onEntry : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('记一笔'),
              ),
              const SizedBox(height: 18),
              item('流水', tab == HomeTab.ledger, () => onTab(HomeTab.ledger)),
              item(
                '统计',
                tab == HomeTab.stats,
                () => onTab(HomeTab.stats),
                key: const Key('open-statistics'),
              ),
              item('资产', tab == HomeTab.assets, () => onTab(HomeTab.assets)),
              item('我的', tab == HomeTab.me, () => onTab(HomeTab.me)),
              if (importEnabled) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
                  child: Text(
                    '工具',
                    style: FlowText.label.copyWith(color: t.ink2),
                  ),
                ),
                item('从钱迹导入', false, onImport),
              ],
              const Spacer(),
              Align(alignment: Alignment.centerLeft, child: badge),
              InkWell(
                key: const Key('sidebar-book'),
                borderRadius: BorderRadius.circular(FlowRadius.segment),
                onTap: onPickBook,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          book?.name ?? '选择账本',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.captionSmall.copyWith(color: t.ink2),
                        ),
                      ),
                      Icon(Icons.unfold_more_rounded, size: 16, color: t.ink3),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
