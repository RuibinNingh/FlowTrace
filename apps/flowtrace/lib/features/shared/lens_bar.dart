import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../ui/ui.dart';
import 'money_format.dart';

/// 顶部的账本名：写着现在看哪几本，点开勾选。流水和统计共用同一个选择。
class LensName extends StatefulWidget {
  const LensName({
    required this.app,
    required this.view,
    this.onManage,
    super.key,
  });
  final AppController app;
  final LedgerView view;
  final VoidCallback? onManage;

  /// 只有一本账时没什么可选的，页面上就不出现。
  static bool useful(LedgerView view) => view.books.length > 1;

  @override
  State<LensName> createState() => _LensNameState();
}

class _LensNameState extends State<LensName> {
  bool _open = false;

  Future<void> _pick() async {
    final box = context.findRenderObject()! as RenderBox;
    setState(() => _open = true);
    await showFtPanel<void>(
      context,
      at: box.localToGlobal(Offset.zero) & box.size,
      label: '看哪些账本',
      builder: (panel) => ListenableBuilder(
        listenable: widget.app.lens,
        builder: (panel, _) => _list(panel),
      ),
    );
    if (mounted) setState(() => _open = false);
  }

  Widget _list(BuildContext panel) {
    final lens = widget.app.lens, view = widget.view;
    final now = lens.of(view);
    if (now == null) return const SizedBox.shrink();
    final shared = {
      for (final book in widget.app.identity?.books ?? const [])
        if (book.shared) book.id,
    };
    final people = widget.app.people.of(view, widget.app.space!);
    String? note(LedgerEntity book) {
      final currency = now.currencyOf(book);
      final others = [
        for (final member in people.inside(book.id))
          if (member.userId != people.me) people.user(member.userId, book.id),
      ];
      final parts = [
        if (others.isNotEmpty)
          '和${others.take(2).join('、')}'
              '${others.length > 2 ? '等 ${others.length} 人' : ''}一起'
        else if (shared.contains(book.id))
          '和别人一起',
        if (currency != 'CNY') MoneyFormat.currencyName(currency),
        if (book.effectiveArchived) '已归档',
      ];
      return parts.isEmpty ? null : parts.join('，');
    }

    final odd = [
      for (final book in now.counted)
        if (now.startOf(book) != now.monthStart) book,
    ];
    final say = [
      if (now.currencies.length > 1) '几种钱不能直接加在一起，合计旁边可以换着看。',
      if (odd.isNotEmpty)
        '${odd.map((book) => book.name).join('、')}从每月 ${now.startOf(odd.first)} 日算起，'
            '放在一起看时都从 ${now.monthStart} 日算。',
    ].join();
    return FtBookPick(
      books: [
        for (final book in view.books)
          FtBookChoice(
            book.id,
            book.name,
            note: note(book),
            on: now.ids.contains(book.id),
            key: ValueKey('pick-book-${book.id}'),
          ),
      ],
      onToggle: (id) async {
        final done = await lens.toggle(view, id);
        if (!done && mounted) showFtToast(context, '至少留一本');
      },
      onOnly: (id) => lens.only(view, id),
      onAll: lens.all,
      say: say.isEmpty ? null : say,
      more: widget.onManage == null ? null : '管理账本、分类与标签',
      onMore: () {
        Navigator.pop(panel);
        widget.onManage!();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final title = widget.app.lens.of(widget.view)?.title ?? '选择账本';
    return Semantics(
      button: true,
      expanded: _open,
      label: '看哪些账本，现在是$title',
      excludeSemantics: true,
      child: InkWell(
        key: const Key('shell-book'),
        borderRadius: BorderRadius.circular(FlowRadius.segment),
        onTap: _pick,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.body.copyWith(
                    color: t.onTop,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AnimatedRotation(
                turns: _open ? .5 : 0,
                duration: FlowMotion.of(context, FlowMotion.fast),
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: t.onTop,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 合计旁边的切换：算谁付的、看哪种钱。没有可换的就不占地方。手机上占满一行，
/// 一个在左一个在右。
class LensChoices extends StatelessWidget {
  const LensChoices({required this.app, required this.lens, super.key});
  final AppController app;
  final LedgerLens lens;

  static bool useful(LedgerLens lens) =>
      lens.mixed || lens.currencies.length > 1;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: lens.mixed
        ? MainAxisAlignment.spaceBetween
        : MainAxisAlignment.end,
    mainAxisSize: FlowLayout.isWide(context)
        ? MainAxisSize.min
        : MainAxisSize.max,
    children: [
      if (lens.mixed)
        FtOptions<bool>(
          key: const Key('lens-who'),
          height: 36,
          drop: 32,
          options: const [
            FtOption(false, '我付的', key: Key('lens-who-me')),
            FtOption(true, '所有人', key: Key('lens-who-all')),
          ],
          selected: lens.who == null,
          onSelected: (everyone) => app.lens.count(everyone: everyone),
        ),
      if (lens.mixed && lens.currencies.length > 1)
        const SizedBox(width: FlowSpace.x2),
      if (lens.currencies.length > 1)
        Flexible(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: FtOptions<String>(
              key: const Key('lens-currency'),
              height: 36,
              drop: 32,
              options: [
                for (final currency in lens.currencies)
                  FtOption(
                    currency,
                    MoneyFormat.currencyName(currency),
                    key: ValueKey('lens-currency-$currency'),
                  ),
              ],
              selected: lens.currency,
              onSelected: app.lens.see,
            ),
          ),
        ),
    ],
  );
}
