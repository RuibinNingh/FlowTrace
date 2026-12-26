import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/bill_search.dart';
import '../../ui/ui.dart';
import '../../core/network/api_failure.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_controller.dart';
import '../../domain/attribution/attribution.dart';
import 'entry_tags.dart';

/// 选择板的外框：左边一句话或几个快捷项，右边“好了”，下面是可以滚动的内容。
class EntryBoard extends StatelessWidget {
  const EntryBoard({
    required this.title,
    required this.child,
    required this.onDone,
    super.key,
  });
  final Widget title, child;
  final VoidCallback onDone;

  static const phoneHeight = 300.0;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: DefaultTextStyle(
                style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
                child: title,
              ),
            ),
            FtTextAction(
              '好了',
              key: const Key('entry-board-done'),
              onPressed: onDone,
            ),
          ],
        ),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 14),
          child: child,
        ),
      ),
    ],
  );
}

/// 选日期：一个月的日历，花得多的日子字更重。
class EntryDateBoard extends StatefulWidget {
  const EntryDateBoard({
    required this.day,
    required this.today,
    required this.spent,
    required this.mondayFirst,
    required this.onPick,
    required this.onFar,
    super.key,
  });
  final String day, today;

  /// 每天花了多少（主单位），决定字重；隐藏金额时传空的。
  final Map<String, double> spent;
  final bool mondayFirst;
  final ValueChanged<String> onPick;

  /// 去更远的年份，打开系统日历。
  final VoidCallback onFar;

  @override
  State<EntryDateBoard> createState() => _EntryDateBoardState();
}

class _EntryDateBoardState extends State<EntryDateBoard> {
  late DateTime _month = _first(widget.day);

  static DateTime _first(String day) {
    final at = businessDate(day);
    return DateTime.utc(at.year, at.month);
  }

  @override
  void didUpdateWidget(EntryDateBoard old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day) _month = _first(widget.day);
  }

  void _shift(int by) =>
      setState(() => _month = DateTime.utc(_month.year, _month.month + by));

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final days = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final lead = (_month.weekday - (widget.mondayFirst ? 1 : 7)) % 7;
    final names = widget.mondayFirst
        ? const ['一', '二', '三', '四', '五', '六', '日']
        : const ['日', '一', '二', '三', '四', '五', '六'];
    Widget cell(int slot) {
      final n = slot - lead + 1;
      if (n < 1 || n > days) return const SizedBox(height: 34);
      final day = isoBusinessDate(DateTime.utc(_month.year, _month.month, n));
      final on = day == widget.day;
      return Semantics(
        button: true,
        selected: on,
        label: '${_month.month}月$n日',
        excludeSemantics: true,
        onTap: () => widget.onPick(day),
        child: InkResponse(
          key: ValueKey('entry-day-$day'),
          radius: 20,
          onTap: () => widget.onPick(day),
          child: Center(
            child: Container(
              height: 34,
              constraints: const BoxConstraints(maxWidth: 46),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? t.fill : null,
                borderRadius: BorderRadius.circular(FlowRadius.pill),
              ),
              child: Text(
                '$n',
                style: FlowText.body.copyWith(
                  height: 1.2,
                  fontFeatures: FlowText.tabular,
                  fontWeight: FlowHeft.amount(widget.spent[day] ?? 0),
                  color: on
                      ? t.onAccent
                      : day == widget.today
                      ? t.accent
                      : day.compareTo(widget.today) > 0
                      ? t.ink2
                      : t.ink,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '上个月',
              visualDensity: VisualDensity.compact,
              onPressed: () => _shift(-1),
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
            ),
            Expanded(
              child: Center(
                child: FtTextAction(
                  '${_month.year}年${_month.month}月',
                  key: const Key('entry-date-far'),
                  onPressed: widget.onFar,
                ),
              ),
            ),
            IconButton(
              tooltip: '下个月',
              visualDensity: VisualDensity.compact,
              onPressed: () => _shift(1),
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
            ),
          ],
        ),
        Row(
          children: [
            for (final name in names)
              Expanded(
                child: Center(
                  child: Text(
                    name,
                    style: FlowText.captionSmall.copyWith(color: t.ink2),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        for (var week = 0; week * 7 < lead + days; week++)
          Row(
            children: [
              for (var d = 0; d < 7; d++) Expanded(child: cell(week * 7 + d)),
            ],
          ),
      ],
    );
  }
}

/// 选择板里的一行：名字，右边一句小字，选中的那行有底色。
class EntryPickRow extends StatelessWidget {
  const EntryPickRow(
    this.title, {
    required this.selected,
    required this.onTap,
    this.value,
    this.leading,
    super.key,
  });
  final Widget? leading;
  final String title;
  final String? value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(FlowRadius.control),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? t.pick : null,
            borderRadius: BorderRadius.circular(FlowRadius.control),
          ),
          child: Row(
            children: [
              if (leading case final leading?) ...[
                leading,
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.body.copyWith(
                    color: selected ? t.picked : t.ink,
                    fontWeight: selected ? FontWeight.w500 : null,
                  ),
                ),
              ),
              if (value case final value?)
                Text(
                  value,
                  style: FlowText.bodySmall.copyWith(
                    color: t.ink2,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 选账户：名字和余额，点一下就选好。
class EntryAccountBoard extends StatelessWidget {
  const EntryAccountBoard({
    required this.accounts,
    required this.view,
    required this.selected,
    required this.money,
    required this.onPick,
    required this.onManage,
    this.none,
    super.key,
  });
  final List<LedgerEntity> accounts;
  final LedgerView view;
  final String? selected;

  /// 不选账户时那一项的名字；为 null 时必须选一个。
  final String? none;
  final String Function(Money) money;
  final ValueChanged<String?> onPick;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (none != null)
          EntryPickRow(
            none!,
            selected: selected == null,
            onTap: () => onPick(null),
          ),
        for (final a in accounts)
          EntryPickRow(
            a.name,
            value: view.balances[a.id]?.value == null
                ? null
                : money(view.balances[a.id]!.value!),
            selected: a.id == selected,
            onTap: () => onPick(a.id),
            key: ValueKey('entry-pick-account-${a.id}'),
          ),
        if (accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Text(
              '还没有可选的账户。',
              style: FlowText.bodySmall.copyWith(color: t.ink2),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: FtTextAction('管理账户', onPressed: onManage),
        ),
      ],
    );
  }
}

/// 选标签：可以选几个，常用的排前面；没有想要的就写个新的。
class EntryTagBoard extends StatefulWidget {
  const EntryTagBoard({
    required this.view,
    required this.bookId,
    required this.selected,
    required this.created,
    required this.canCreate,
    required this.onToggle,
    required this.onCreate,
    super.key,
  });
  final LedgerView view;
  final String bookId;
  final Set<String> selected;
  final Map<String, NewTag> created;
  final bool canCreate;
  final ValueChanged<String> onToggle;
  final ValueChanged<String> onCreate;

  @override
  State<EntryTagBoard> createState() => _EntryTagBoardState();
}

class _EntryTagBoardState extends State<EntryTagBoard> {
  final _name = TextEditingController();
  late final Map<String, int> _uses = tagUses(widget.view);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final name = _name.text.replaceFirst(RegExp('^#+'), '').trim();
    if (name.isEmpty) return;
    widget.onCreate(name);
    _name.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final all = entryTags(widget.view, widget.bookId);
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    all.sort((a, b) {
      final used = (_uses[b.id] ?? 0).compareTo(_uses[a.id] ?? 0);
      return used != 0 ? used : order[a.id]!.compareTo(order[b.id]!);
    });
    final word = foldSearchText(
      _name.text.replaceFirst(RegExp('^#+'), '').trim(),
    );
    // Archived tags come back only when their name is being typed.
    final shown = [
      for (final tag in all)
        if (widget.selected.contains(tag.id) ||
            (word.isEmpty
                ? !tag.effectiveArchived
                : foldSearchText(tag.name).contains(word) &&
                      (!tag.effectiveArchived || widget.canCreate)))
          tag,
    ];
    final known = {for (final tag in all) tag.id};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final id in widget.selected)
              if (!known.contains(id))
                FtChoice(
                  widget.created[id]?.name ?? '原有标签',
                  key: ValueKey('entry-tag-$id'),
                  selected: true,
                  onTap: () => widget.onToggle(id),
                ),
            for (final tag in shown)
              FtChoice(
                tag.name,
                key: ValueKey('entry-tag-${tag.id}'),
                detail: tag.effectiveArchived ? '恢复并使用' : null,
                selected: widget.selected.contains(tag.id),
                onTap: () => widget.onToggle(tag.id),
              ),
          ],
        ),
        if (widget.canCreate) ...[
          SizedBox(height: shown.isEmpty && widget.selected.isEmpty ? 0 : 10),
          Row(
            children: [
              Expanded(
                child: FtInputCell(
                  label: '新标签',
                  aside: true,
                  fieldKey: const Key('entry-tag-name'),
                  controller: _name,
                  hint: '没有想要的？写在这里',
                  maxLength: 80,
                  onChanged: (_) => setState(() {}),
                  onSubmit: _add,
                ),
              ),
              const SizedBox(width: 4),
              FtTextAction(
                '加上',
                key: const Key('entry-tag-create'),
                onPressed: word.isEmpty ? null : _add,
              ),
            ],
          ),
        ] else if (all.isEmpty)
          Text('这个账本还没有标签。', style: FlowText.bodySmall.copyWith(color: t.ink2)),
      ],
    );
  }
}

/// 选谁付的：我、一起记的人、我建的人物；没有这个人就写个名字。
class EntryPayerBoard extends StatefulWidget {
  const EntryPayerBoard({
    required this.controller,
    required this.people,
    required this.bookId,
    required this.selected,
    required this.onPick,
    super.key,
  });
  final PeopleController controller;
  final BillPeople people;
  final String bookId;
  final Payer? selected;
  final ValueChanged<Payer> onPick;

  @override
  State<EntryPayerBoard> createState() => _EntryPayerBoardState();
}

class _EntryPayerBoardState extends State<EntryPayerBoard> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    final known = widget.people.persons
        .where((person) => !person.archived && person.name == name)
        .firstOrNull;
    if (known != null) return widget.onPick(Payer.person(known.id));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await widget.controller.addPerson(name);
      if (mounted) widget.onPick(Payer.person(id));
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = '没有加上，请再试一次');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _what(Payer payer) {
    if (payer.person != null) return '我建的人物';
    if (payer.member == widget.people.me) return '用我的账户';
    final member = widget.people.book(widget.bookId)?.member(payer.member);
    return member?.consent == 'on' ? '一起记的人' : '还没同意替记';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft, people = widget.people, now = widget.selected;
    final choices = people.choices(widget.bookId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final payer in [
          ...choices,
          // Someone else's person, or a member who has left, stays pickable.
          if (now?.id != null && !choices.contains(now)) now!,
        ])
          EntryPickRow(
            people.payerName(payer, widget.bookId)!,
            key: ValueKey('entry-pick-payer-${payer.id}'),
            leading: payer.person != null
                ? FtFace.person(payer.id!)
                : FtFace(payer.id!, photo: widget.controller.face(payer.id!)),
            value: _what(payer),
            selected: payer == now,
            onTap: () => widget.onPick(payer),
          ),
        if (people.shared(widget.bookId))
          EntryPickRow(
            '先不写',
            key: const ValueKey('entry-pick-payer-none'),
            leading: const FtFace.blank(),
            value: '想起来再补',
            selected: now?.id == null,
            onTap: () => widget.onPick(const Payer.unknown()),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: FtInputCell(
                label: '新的人物',
                aside: true,
                fieldKey: const Key('entry-person-name'),
                controller: _name,
                hint: '没有这个人？写个名字，比如外婆',
                maxLength: 40,
                onChanged: (_) => setState(() => _error = null),
                onSubmit: _add,
              ),
            ),
            const SizedBox(width: 4),
            FtTextAction(
              '加上',
              key: const Key('entry-person-create'),
              onPressed: _busy || _name.text.trim().isEmpty ? null : _add,
            ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: FlowText.caption.copyWith(color: t.danger),
              ),
            ),
          ),
      ],
    );
  }
}
