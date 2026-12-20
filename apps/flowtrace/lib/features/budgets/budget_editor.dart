import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';

class BudgetEditor extends StatefulWidget {
  const BudgetEditor({
    required this.app,
    required this.space,
    required this.book,
    required this.periodStart,
    required this.periodEndExclusive,
    this.existing,
    this.copyFrom,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerEntity book;
  final String periodStart, periodEndExclusive;
  final LedgerEntity? existing;
  final Map<String, Object?>? copyFrom;
  @override
  State<BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends State<BudgetEditor> {
  late final String _entityId = widget.existing?.id ?? const Uuid().v4();
  late final _stream = widget.app.ledger.watch(
    widget.space,
    query: const LedgerQuery(includeArchived: true),
  );
  late final TextEditingController _total;
  final Map<String, TextEditingController> _limits = {};
  late String _mode;
  bool _busy = false;
  bool _revealAmounts = false;
  late bool _wasHidden;
  bool get _concealAmounts =>
      widget.app.preferences.value.hideAmounts && !_revealAmounts;

  void _privacyChanged() {
    final hidden = widget.app.preferences.value.hideAmounts;
    if (_wasHidden != hidden && mounted) {
      setState(() {
        _wasHidden = hidden;
        _revealAmounts = false;
      });
    }
  }

  String? _error;
  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  String get _currency => widget.book.payload['currency'] as String;
  int get _scale => currencyScales[_currency]!;

  @override
  void initState() {
    super.initState();
    _wasHidden = widget.app.preferences.value.hideAmounts;
    widget.app.preferences.addListener(_privacyChanged);
    final data =
        widget.existing?.editablePayload ??
        widget.copyFrom ??
        <String, Object?>{};
    _total = TextEditingController(
      text: data['total'] == null
          ? ''
          : Money.fromJson(data['total']).display(),
    );
    for (final raw in data['categories'] as List? ?? []) {
      final row = raw as Map;
      _limits[row['category_id'] as String] = TextEditingController(
        text: Money.fromJson(row['limit']).display(),
      );
    }
    _mode = data['total'] == null && _limits.isNotEmpty
        ? 'categories'
        : _limits.isEmpty
        ? 'total'
        : 'mixed';
  }

  @override
  void dispose() {
    widget.app.preferences.removeListener(_privacyChanged);
    _total.dispose();
    for (final c in _limits.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_current) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final categories = <Map<String, Object?>>[];
      if (_mode != 'total') {
        for (final e in _limits.entries) {
          final amount = parseDisplay(e.value.text.trim(), _currency, _scale);
          if (amount.minor < BigInt.zero) {
            throw const DomainError('budget.negative');
          }
          categories.add({'category_id': e.key, 'limit': amount.toJson()});
        }
      }
      final total = _mode == 'categories'
          ? null
          : parseDisplay(_total.text.trim(), _currency, _scale);
      if (total != null && total.minor < BigInt.zero) {
        throw const DomainError('budget.negative');
      }
      if (!_current) return;
      await widget.app.ledger.save(
        widget.space,
        entityType: 'budget',
        scopeId: widget.book.id,
        entityId: _entityId,
        baseRevision: widget.existing?.revision,
        payload: {
          'period_start': widget.periodStart,
          'period_end_exclusive': widget.periodEndExclusive,
          'total': total?.toJson(),
          'categories': categories,
          'carry_forward': widget.existing?.payload['carry_forward'] ?? false,
        },
      );
      if (mounted && _current) Navigator.pop(context, true);
    } on DomainError catch (e) {
      if (_current) {
        setState(
          () => _error = switch (e.code) {
            'budget.total_below_categories' => '总预算不能低于分类预算之和。',
            'budget.overlapping_categories' => '不能同时给父分类和子分类设置预算。',
            'budget.negative' => '预算金额不能为负。',
            _ => '预算没有保存。请检查金额和分类，填好的内容都还在。',
          },
        );
      }
    } catch (_) {
      if (_current) setState(() => _error = '预算没有保存，填好的内容都还在，请再试一次。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      final title = widget.existing == null ? '设置预算' : '编辑预算';
      if (!_current) {
        return const FtPage(
          title: '预算',
          children: [FtEmpty(title: '已切换到其他账号', message: '请返回当前账本。')],
        );
      }
      return StreamBuilder<LedgerView>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return FtPage(
              title: title,
              children: const [
                FtEmpty(title: '预算暂时读不出来', message: '请返回后再试一次。'),
              ],
            );
          }
          final view = snapshot.data;
          if (view == null) return FtPage(title: title, children: const []);
          if (view.find('book', widget.book.id) == null) {
            return FtPage(
              title: title,
              children: const [
                FtEmpty(title: '看不到这个账本', message: '你可能已经不是这个账本的成员。'),
              ],
            );
          }
          final allowed = widget.existing == null
              ? view.canCreate('budget', widget.book.id)
              : view.find('budget', widget.existing!.id)?.canEdit == true;
          final categories = view.categories
              .where(
                (c) =>
                    c.scopeId == widget.book.id &&
                    c.payload['kind'] == 'expense' &&
                    (!c.effectiveArchived || _limits.containsKey(c.id)),
              )
              .toList();
          return AbsorbPointer(
            absorbing: _busy,
            child: FtPage(
              title: title,
              bottom: FtActionBar(
                button: FtButton(
                  '保存预算',
                  key: const Key('save-budget'),
                  // FtActionBar lays the button out in a Row on wide screens.
                  expand: !FlowLayout.isWide(context),
                  busy: _busy,
                  onPressed: !allowed ? null : _save,
                ),
                caption: allowed ? '保存后会自动同步' : '你只能查看这个账本的预算',
              ),
              children: _form(context, categories),
            ),
          );
        },
      );
    },
  );

  List<Widget> _form(BuildContext context, List<LedgerEntity> categories) {
    final t = context.ft;
    final last = isoBusinessDate(
      businessDate(widget.periodEndExclusive).subtract(const Duration(days: 1)),
    );
    final start = businessDate(widget.periodStart), end = businessDate(last);
    TextField amountField(
      Key key,
      TextEditingController controller,
      String label,
    ) => TextField(
      key: key,
      controller: controller,
      obscureText: _concealAmounts,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
    );
    return [
      FtHeroBlock(
        children: [
          FtLabel('${widget.book.name} · $_currency'),
          const SizedBox(height: 6),
          Text(
            '${start.year}年${start.month}月${start.day}日 – '
            '${end.year == start.year ? '' : '${end.year}年'}${end.month}月${end.day}日',
            style: FlowText.leadSmall.copyWith(color: t.ink),
          ),
        ],
      ),
      Padding(
        padding: ftPagePadding(context, bottom: FlowSpace.x4),
        child: Wrap(
          spacing: FlowSpace.x2,
          runSpacing: FlowSpace.x2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FtSegmented<String>(
              key: const Key('budget-mode'),
              segments: const [
                ('total', '总预算'),
                ('categories', '按分类'),
                ('mixed', '两者都设'),
              ],
              selected: _mode,
              onChanged: (v) => setState(() => _mode = v),
            ),
            if (widget.app.preferences.value.hideAmounts)
              FtButton.text(
                _revealAmounts ? '隐藏本次金额' : '显示本次金额',
                key: const Key('budget-reveal-amounts'),
                icon: _revealAmounts
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                onPressed: () =>
                    setState(() => _revealAmounts = !_revealAmounts),
              ),
          ],
        ),
      ),
      if (_mode != 'categories')
        Padding(
          padding: ftPagePadding(context, bottom: FlowSpace.x2),
          child: amountField(
            const Key('budget-total'),
            _total,
            '总预算（$_currency）',
          ),
        ),
      if (_mode != 'total') ...[
        const FtSectionHeader('分类预算', caption: '父分类已包含子分类'),
        FtGroup(
          children: [
            for (final category in categories) ...[
              FtListItem(
                key: ValueKey('budget-pick-${category.id}'),
                leading: FtGlyph.of(
                  category.name,
                  glyph: category.payload['glyph'] as String?,
                  size: FtGlyphSize.small,
                ),
                title:
                    '${category.payload['parent_id'] == null ? '' : '↳ '}${category.name}',
                trailing: Checkbox(
                  value: _limits.containsKey(category.id),
                  onChanged: (selected) => _toggle(category.id, selected),
                ),
                onTap: () =>
                    _toggle(category.id, !_limits.containsKey(category.id)),
              ),
              if (_limits.containsKey(category.id))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: FlowSpace.x2),
                  child: amountField(
                    ValueKey('budget-category-${category.id}'),
                    _limits[category.id]!,
                    '${category.name}限额（$_currency）',
                  ),
                ),
            ],
          ],
        ),
      ],
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x5),
        child: Text(
          '标了“不计入预算”的账单不占预算。总预算等于分类预算之和时只统计这些分类；大于时还包括其他分类。',
          style: FlowText.captionSmall.copyWith(color: t.ink2),
        ),
      ),
      if (_error != null)
        Padding(
          padding: ftPagePadding(context, top: FlowSpace.x3),
          child: Text(
            _error!,
            key: const Key('budget-error'),
            style: FlowText.caption.copyWith(color: t.danger),
          ),
        ),
    ];
  }

  void _toggle(String id, bool? selected) => setState(() {
    if (selected == true) {
      _limits.putIfAbsent(id, TextEditingController.new);
    } else {
      final controller = _limits.remove(id);
      if (controller != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => controller.dispose(),
        );
      }
    }
  });
}
