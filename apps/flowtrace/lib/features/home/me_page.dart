import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/auto_sync.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/people_source.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../management/management_page.dart' show ManagementSection;
import '../people/people_page.dart';
import '../people/persons_page.dart';
import '../protection/protection_settings_page.dart';
import '../shared/bill_line.dart';
import '../shared/money_format.dart';

enum _Part { book, data, show, safe }

/// 「我的」：账本立在书架上，下面是这本账、数据、显示和账号。
class MePage extends StatefulWidget {
  const MePage({
    required this.app,
    required this.space,
    required this.view,
    required this.book,
    required this.onSelectBook,
    required this.onNewBook,
    required this.onManage,
    required this.onDrafts,
    required this.onNotes,
    required this.onBudget,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerView view;
  final LedgerEntity? book;
  final ValueChanged<String> onSelectBook;
  final ValueChanged<ManagementSection> onManage;

  /// 为 null 时这里不能新建。
  final VoidCallback? onNewBook;
  final VoidCallback onDrafts, onNotes, onBudget;

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  late final _drafts = widget.app.ledger.watchDrafts(widget.space);
  _Part _part = _Part.book;
  bool _from = false, _saving = false;

  // What the shelf says, worked out once for each new view.
  LedgerView? _counted;
  final _bills = <String, List<LedgerEntity>>{};

  AppController get _app => widget.app;
  AppPreferences get _preferences => _app.preferences.value;
  bool get _signedIn => _app.identity != null;
  bool get _online => _app.identity?.online == true;

  void _count() {
    if (_counted == widget.view) return;
    _counted = widget.view;
    _bills.clear();
    for (final bill in widget.view.bills) {
      final book = bill.brief.book;
      if (book != null) (_bills[book] ??= []).add(bill);
    }
  }

  // ---------------------------------------------------------------- 顶部

  String _story(List<LedgerEntity> bills) {
    if (bills.isEmpty) return '还没开始记';
    final days = {for (final bill in bills) ?bill.brief.day};
    if (days.isEmpty) return '还没开始记';
    final first = businessDate(
      days.reduce((a, b) => a.compareTo(b) < 0 ? a : b),
    );
    final year = first.year == DateTime.now().year ? '' : '${first.year}年';
    return '从$year${first.month}月${first.day}日开始，有 ${days.length} 天记了账';
  }

  Widget _shelf() {
    final books = widget.view.books;
    final most = books.fold(
      1,
      (most, book) => (_bills[book.id]?.length ?? 0) > most
          ? _bills[book.id]!.length
          : most,
    );
    return FtShelf(
      onAdd: widget.onNewBook,
      addKey: const Key('me-new-book'),
      children: FtDrop(
        selected: widget.book?.id,
        onSelected: (id) => widget.onSelectBook(id as String),
        radius: 9,
        outset: 4,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, book) in books.indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              FtDropSpot(
                value: book.id,
                child: FtSpine(
                  key: ValueKey('me-book-${book.id}'),
                  name: book.name,
                  weight: (_bills[book.id]?.length ?? 0) / most,
                  selected: book.id == widget.book?.id,
                  onTap: () => widget.onSelectBook(book.id),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- 这本账

  bool get _canEditBook {
    final book = widget.book;
    return book != null &&
        widget.view.writable &&
        book.canEdit &&
        !book.conflicted &&
        book.editablePayload != null;
  }

  Future<void> _startOn(int day) async {
    final id = widget.book?.id;
    if (id == null || _saving) return;
    final ledger = _app.ledger, space = widget.space;
    // Also runs from the toast, when this page may be gone.
    Future<(String, int)> save(int day) async {
      final book = (await ledger.read(space)).find('book', id);
      final payload = book?.editablePayload;
      if (book == null || payload == null || !book.canEdit) {
        throw const DomainError('ledger.read_only');
      }
      final before = payload['month_start_day'] as int? ?? 1;
      if (before != day) {
        await ledger.save(
          space,
          entityType: 'book',
          scopeId: book.scopeId,
          entityId: book.id,
          baseRevision: book.revision,
          payload: {...payload, 'month_start_day': day},
        );
      }
      return (book.name, before);
    }

    setState(() => _saving = true);
    try {
      final (name, before) = await save(day);
      if (!mounted || before == day) return;
      showFtToast(
        context,
        '$name每月从 $day 日算起',
        action: '撤销',
        onAction: () async {
          try {
            await save(before);
          } catch (_) {
            if (mounted) showFtToast(context, '没能撤销，请再选一次。');
          }
        },
      );
    } catch (_) {
      if (mounted) showFtToast(context, '没能改好，仍按原来的日子算。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _who() {
    final book = widget.book;
    if (book != null && _app.people.has(PeopleFeature.people)) {
      final people = _app.people.of(widget.view, widget.space);
      final others = [
        for (final member in people.inside(book.id))
          if (member.userId != people.me) people.user(member.userId, book.id),
      ];
      final asks = people
          .book(book.id)
          ?.requests
          .where((one) => one.by != people.me && one.subject != people.me)
          .length;
      if (asks != null && asks > 0) return '有 $asks 件事等你点头';
      return others.isEmpty ? '只有我' : others.join('、');
    }
    final brief = _app.identity?.books
        .where((book) => book.id == widget.book?.id)
        .firstOrNull;
    return brief == null
        ? '看看有谁'
        : brief.shared
        ? '和别人一起记'
        : '只有我';
  }

  List<Widget> _bookPart() {
    final book = widget.book, view = widget.view;
    if (book == null) {
      return [
        FtEmpty(
          title: '从一本账本开始',
          message: '先建一本账，再记下第一笔收支。',
          action: widget.onNewBook == null ? null : '建一本账',
          onAction: widget.onNewBook,
        ),
      ];
    }
    final from = book.payload['month_start_day'] as int? ?? 1;
    final categories = view.categories
        .where((e) => e.scopeId == book.id)
        .length;
    final tags = view.tags
        .where((e) => e.scopeId == book.id && e.payload['kind'] != 'group')
        .length;
    final cell = context.ft.surface2;
    return [
      FtBlock(
        '这本账',
        children: [
          FtTiles(
            children: [
              FtTile(
                key: const Key('me-categories'),
                label: '分类',
                value: categories == 0 ? '还没有' : '$categories 个',
                onTap: () => widget.onManage(ManagementSection.categories),
              ),
              FtTile(
                key: const Key('me-tags'),
                label: '标签',
                value: tags == 0 ? '还没有' : '$tags 个',
                onTap: () => widget.onManage(ManagementSection.tags),
              ),
              FtTile(
                key: const Key('me-budget'),
                label: '预算',
                value: _budget(book),
                onTap: widget.onBudget,
              ),
              FtTile(
                key: const Key('me-month-start'),
                label: '每月从',
                value: '$from 日算起',
                expanded: _from,
                onTap: () => setState(() => _from = !_from),
              ),
            ],
          ),
          FtMore(
            open: _from,
            child: FtBoard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: FlowSpace.x2),
                    child: Text(
                      _canEditBook
                          ? '从发工资那天开始算，更容易看出这个月还剩多少。'
                          : '这本账你只能看，要改请找管这本账的人。',
                      style: FlowText.caption.copyWith(color: context.ft.ink2),
                    ),
                  ),
                  FtDayPick(
                    selected: from,
                    ground: cell,
                    onSelected: _canEditBook && !_saving ? _startOn : null,
                  ),
                ],
              ),
            ),
          ),
          FtTiles(
            children: [
              if (_signedIn)
                FtTile(
                  key: const Key('me-members'),
                  label: '一起记的人',
                  value: _online || _app.people.has(PeopleFeature.people)
                      ? _who()
                      : '联网后能看',
                  onTap: () => openPeople(context, _app, book.id),
                ),
              if (_signedIn && _app.people.has(PeopleFeature.people))
                FtTile(
                  key: const Key('me-persons'),
                  label: '人物',
                  value: switch (_app.people.persons
                      .where((one) => !one.archived)
                      .length) {
                    0 => '家里人、朋友',
                    final n => '$n 个',
                  },
                  onTap: () => openPersons(context, _app),
                ),
              StreamBuilder<List<LedgerDraft>>(
                stream: _drafts,
                builder: (context, drafts) => FtTile(
                  key: const Key('me-drafts'),
                  label: '没记完的',
                  value: switch (drafts.data?.length ?? 0) {
                    0 => '没有',
                    final n => '$n 笔',
                  },
                  onTap: widget.onDrafts,
                ),
              ),
              FtTile(
                key: const Key('me-notes'),
                label: '随手备注',
                value: _app.drafts.isEmpty ? '没有' : '${_app.drafts.length} 条',
                onTap: widget.onNotes,
              ),
              FtTile(
                key: const Key('me-books'),
                label: '账本设置',
                value: '改名、复制、删除',
                onTap: () => widget.onManage(ManagementSection.books),
              ),
            ],
          ),
        ],
      ),
    ];
  }

  // ---------------------------------------------------------------- 数据

  List<Widget> _dataPart() => [
    FtBlock(
      '搬进来，带出去',
      children: [
        FtTiles(
          children: [
            FtTile(
              key: const Key('me-import'),
              lead: true,
              label: '从钱迹导入',
              value: '把以前的账搬过来，大约一分钟',
              onTap: () => Navigator.pushNamed(context, '/data-tools'),
            ),
            FtTile(
              key: const Key('me-export'),
              label: '导出',
              value: 'Excel、JSON',
              onTap: () => Navigator.pushNamed(
                context,
                '/data-tools',
                arguments: 'export',
              ),
            ),
            ListenableBuilder(
              listenable: _app.autoSync,
              builder: (context, _) => FtTile(
                key: const Key('me-sync'),
                label: '同步',
                value: _app.autoSync.label,
                warning: _app.autoSync.phase == AutoSyncPhase.attention,
                onTap: () => Navigator.pushNamed(context, '/sync'),
              ),
            ),
            if (_online &&
                _app.identity?.serverIdentity?.supports('mcp-v1') == true)
              FtTile(
                key: const Key('me-ai'),
                label: '连接 AI',
                value: '让它帮你查账、记账',
                onTap: () => Navigator.pushNamed(
                  context,
                  '/ai-access',
                  arguments: widget.book?.id,
                ),
              ),
          ],
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------- 显示

  Future<void> _prefer(AppPreferences next) async {
    try {
      await _app.preferences.update(next);
    } catch (_) {
      if (mounted) showFtToast(context, '没能保存，仍用原来的设置。');
    }
  }

  /// 自己的三笔账，一大一中一小；还没有账时用编的。
  Widget _sample() {
    final view = widget.view, book = widget.book;
    final currency = book?.payload['currency'] as String? ?? 'CNY';
    final mine = [
      if (book != null)
        for (final bill in _bills[book.id] ?? const <LedgerEntity>[])
          if (bill.brief.billType == 'expense')
            if (Money.fromJson(bill.payload['money']) case final money
                when money.currency == currency)
              (bill, money),
    ]..sort((a, b) => b.$2.minor.compareTo(a.$2.minor));
    if (mine.length >= 3) {
      final few = [mine.first, mine[mine.length ~/ 2], mine.last];
      final one = few.first.$2;
      return FtSample(
        lead: '花了',
        value: MoneyFormat.listed(
          _preferences,
          Money(
            one.currency,
            one.currencyScale,
            few.fold(BigInt.zero, (sum, item) => sum + item.$2.minor),
          ),
          'expense',
          bookCurrency: currency,
        ),
        children: [
          for (final (bill, _) in few)
            BillLine(
              view: view,
              bill: bill,
              preferences: _preferences,
              currency: currency,
              dense: true,
            ),
        ],
      );
    }
    return FtSample(
      lead: '花了',
      value: MoneyFormat.listed(
        _preferences,
        Money('CNY', 2, BigInt.from(63100)),
        'expense',
      ),
      children: [
        for (final (note, category, cents) in const [
          ('冬季外套', '衣服', 45900),
          ('和朋友吃饭', '晚餐', 16800),
          ('坐地铁', '地铁', 400),
        ])
          FtBillLine(
            leading: _preferences.showCategoryIcons
                ? FtGlyph.of(category, size: FtGlyphSize.small)
                : null,
            title: _preferences.preferNote ? note : category,
            detail: _preferences.preferNote ? category : note,
            amount: MoneyFormat.listed(
              _preferences,
              Money('CNY', 2, BigInt.from(cents)),
              'expense',
            ),
            yuan: _preferences.hideAmounts ? 0 : cents / 100,
            color: MoneyFormat.colorOverride(
              context,
              _preferences,
              FtTone.expense,
            ),
            dense: true,
          ),
      ],
    );
  }

  /// 管着今天的那份预算有多少。
  String _budget(LedgerEntity book) {
    final now = isoBusinessDate(DateTime.now());
    for (final budget in widget.view.budgets) {
      if (budget.scopeId != book.id) continue;
      final p = budget.payload;
      if (p case {
        'period_start': final String start,
        'period_end_exclusive': final String end,
        'total': final Map<String, Object?> total,
      } when start.compareTo(now) <= 0 && end.compareTo(now) > 0) {
        return '这个月 ${MoneyFormat.listed(_preferences, Money.fromJson(total), null, bookCurrency: book.payload['currency'] as String? ?? 'CNY')}';
      }
    }
    return '每月花多少';
  }

  List<Widget> _showPart() {
    final saved = _app.preferences, value = saved.value;
    final can = saved.ready && !saved.saving && !saved.needsRecovery;
    return [
      FtBlock(
        '显示',
        children: [
          _sample(),
          FtOptionItem<ThemeMode>(
            key: const Key('me-theme'),
            title: '外观',
            value: value.themeMode,
            options: const [
              FtOption(ThemeMode.system, '跟随系统'),
              FtOption(ThemeMode.light, '浅色'),
              FtOption(ThemeMode.dark, '深色'),
            ],
            onChanged: !can
                ? null
                : (mode) => _prefer(value.copyWith(themeMode: mode)),
          ),
          FtOptionItem<bool>(
            key: const Key('me-title'),
            title: '标题写',
            value: value.preferNote,
            options: const [FtOption(true, '备注'), FtOption(false, '分类')],
            onChanged: !can
                ? null
                : (note) => _prefer(value.copyWith(preferNote: note)),
          ),
          FtOptionItem<bool>(
            key: const Key('me-week'),
            title: '一周从',
            value: value.weekStartsMonday,
            options: const [FtOption(true, '周一'), FtOption(false, '周日')],
            onChanged: !can
                ? null
                : (monday) => _prefer(value.copyWith(weekStartsMonday: monday)),
          ),
          FtSwitchItem(
            key: const Key('me-hide-amounts'),
            title: '隐藏金额',
            value: value.hideAmounts,
            onChanged: !can
                ? null
                : (hide) => _prefer(value.copyWith(hideAmounts: hide)),
          ),
          ListenableBuilder(
            listenable: _app.labs,
            builder: (context, _) {
              Widget flip(
                String key,
                String title,
                bool value,
                Future<void> Function(bool on) save,
              ) => FtSwitchItem(
                key: Key(key),
                title: title,
                value: value,
                onChanged: (on) async {
                  try {
                    await save(on);
                  } catch (_) {
                    if (context.mounted) {
                      showFtToast(context, '没能保存，请再试一次。');
                    }
                  }
                },
              );
              final labs = _app.labs;
              return Column(
                children: [
                  flip('me-glass', '液态玻璃', labs.glass, labs.setGlass),
                  if (labs.glass)
                    flip('me-steady', '滑过时按钮不变形', labs.steady, labs.setSteady),
                ],
              );
            },
          ),
          FtListItem(
            key: const Key('open-settings'),
            title: '更多设置',
            value: '首页、功能、服务器',
            onTap: () => Navigator.pushNamed(context, '/settings'),
          ),
        ],
      ),
    ];
  }

  // ---------------------------------------------------------------- 账号

  List<Widget> _safePart() {
    final identity = _app.identity;
    final devices =
        identity?.sessions.where((item) => !item.revoked).length ?? 0;
    return [
      FtBlock(
        _signedIn ? '账号' : '其他',
        children: [
          FtTiles(
            children: [
              if (identity != null) ...[
                FtTile(
                  key: const Key('me-account'),
                  label: '账号',
                  value: identity.account?.username ?? '去登录',
                  onTap: () => Navigator.pushNamed(context, '/account'),
                ),
                FtTile(
                  key: const Key('me-devices'),
                  label: '登录的设备',
                  value: devices == 0 ? '看看有哪些' : '$devices 台',
                  onTap: () => Navigator.pushNamed(context, '/account'),
                ),
              ],
              if (_app.protection.supported)
                ListenableBuilder(
                  listenable: _app.protection,
                  builder: (context, _) => FtTile(
                    key: const Key('me-lock'),
                    label: '打开时要密码',
                    value: _app.protection.enabled ? '开着' : '没开',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ProtectionSettingsPage(controller: _app.protection),
                      ),
                    ),
                  ),
                ),
              FtTile(
                key: const Key('me-about'),
                label: '关于流迹',
                value: '版本和更新',
                onTap: () => Navigator.pushNamed(context, '/settings'),
              ),
              FtTile(
                key: const Key('me-help'),
                label: '帮助与反馈',
                value: '问题报告、开源许可',
                onTap: _help,
              ),
            ],
          ),
        ],
      ),
    ];
  }

  Future<void> _help() => showFtSheet<void>(
    context,
    title: '帮助与反馈',
    builder: (sheet) => Column(
      children: [
        FtPickItem(
          title: '问题报告',
          subtitle: '看看出过什么问题，导出给开发者',
          onTap: () {
            Navigator.pop(sheet);
            Navigator.pushNamed(context, '/diagnostics');
          },
        ),
        FtPickItem(
          title: '开源许可',
          onTap: () {
            Navigator.pop(sheet);
            showLicensePage(context: context, applicationName: '流迹');
          },
        ),
      ],
    ),
  );

  // ---------------------------------------------------------------- 页面

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_app.preferences, ?_app.identity]),
    builder: (context, _) {
      _count();
      final wide = FlowLayout.isWide(context);
      final book = widget.book;
      final bills = _bills[book?.id] ?? const <LedgerEntity>[];
      final part = !_signedIn && _part == _Part.data ? _Part.book : _part;
      return FtTopPage(
        title: '我的',
        back: false,
        listKey: const Key('me-list'),
        id: wide ? 'all' : part,
        figure: FtTopFigure(
          lead: book?.name ?? '还没有账本',
          value: book == null ? '' : '${bills.length}',
          unit: book == null ? null : '笔',
          text: book == null ? '建一本，就能开始记' : _story(bills),
          turn: book?.id,
          valueKey: const Key('me-count'),
        ),
        picture: _shelf(),
        options: wide
            ? null
            : FtOptions<_Part>(
                options: [
                  const FtOption(_Part.book, '账本', key: Key('me-part-book')),
                  if (_signedIn)
                    const FtOption(_Part.data, '数据', key: Key('me-part-data')),
                  const FtOption(_Part.show, '显示', key: Key('me-part-show')),
                  FtOption(
                    _Part.safe,
                    _signedIn ? '账号' : '其他',
                    key: const Key('me-part-safe'),
                  ),
                ],
                selected: part,
                onSelected: (next) => setState(() => _part = next),
              ),
        children: wide
            ? [
                FtSplit(
                  columns: [
                    _bookPart(),
                    _showPart(),
                    [if (_signedIn) ..._dataPart(), ..._safePart()],
                  ],
                ),
              ]
            : switch (part) {
                _Part.book => _bookPart(),
                _Part.data => _dataPart(),
                _Part.show => _showPart(),
                _Part.safe => _safePart(),
              },
      );
    },
  );
}

/// 应用里统一的同步状态徽标。点按打开同步页。
Widget syncBadge(
  BuildContext context,
  AppController app, {
  bool brief = false,
}) {
  final sync = app.autoSync;
  final state = switch (sync.phase) {
    AutoSyncPhase.syncing => FtSyncState.syncing,
    AutoSyncPhase.attention => FtSyncState.attention,
    AutoSyncPhase.offline => FtSyncState.offline,
    AutoSyncPhase.idle =>
      sync.pending > 0 ? FtSyncState.pending : FtSyncState.synced,
  };
  return FtSyncBadge(
    key: const Key('sync-badge'),
    state: state,
    text: app.identity == null ? '仅本机' : sync.label,
    brief: brief,
    onTap: app.identity == null
        ? null
        : () => Navigator.pushNamed(context, '/sync'),
  );
}
