import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';

/// [FtBookPick] 里的一本。
final class FtBookChoice {
  const FtBookChoice(this.id, this.name, {this.note, this.on = true, this.key});
  final String id, name;

  /// 名字后面的小字：“和阿宁一起”“日元”“已归档”。
  final String? note;
  final bool on;
  final Key? key;
}

/// 勾选账本的清单。前面的勾是加上或去掉，点名字是只看这一本。
class FtBookPick extends StatelessWidget {
  const FtBookPick({
    required this.books,
    required this.onToggle,
    required this.onOnly,
    required this.onAll,
    this.title = '看哪些账本',
    this.say,
    this.more,
    this.onMore,
    super.key,
  });
  final String title;
  final List<FtBookChoice> books;
  final ValueChanged<String> onToggle, onOnly;
  final VoidCallback onAll;

  /// 清单下面的一句说明。
  final String? say;

  /// 最下面去别处的一项。
  final String? more;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final on = books.where((book) => book.on).length;
    final line = BorderSide(color: t.line);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: FlowText.bodySmall.copyWith(
                      color: t.ink2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                FtTextAction(
                  '全选',
                  key: const Key('book-pick-all'),
                  onPressed: on == books.length ? null : onAll,
                ),
              ],
            ),
          ),
          for (final book in books)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: line)),
              child: _Row(
                book: book,
                alone: book.on && on == 1,
                onToggle: () => onToggle(book.id),
                onOnly: () => onOnly(book.id),
              ),
            ),
          if (say case final say?)
            Container(
              decoration: BoxDecoration(border: Border(top: line)),
              padding: const EdgeInsets.fromLTRB(0, 10, 0, 2),
              child: Text(say, style: FlowText.caption.copyWith(color: t.ink2)),
            ),
          if (more case final more?)
            DecoratedBox(
              decoration: BoxDecoration(
                border: say == null ? Border(top: line) : null,
              ),
              child: InkWell(
                key: const Key('book-pick-more'),
                borderRadius: BorderRadius.circular(FlowRadius.segment),
                onTap: onMore,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 46),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    more,
                    style: FlowText.bodySmall.copyWith(
                      color: t.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.book,
    required this.alone,
    required this.onToggle,
    required this.onOnly,
  });
  final FtBookChoice book;
  final bool alone;
  final VoidCallback onToggle, onOnly;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Row(
        children: [
          Semantics(
            checked: book.on,
            label: book.name,
            child: InkResponse(
              key: ValueKey('book-tick-${book.id}'),
              onTap: onToggle,
              radius: 24,
              child: SizedBox(
                width: 40,
                height: 50,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FtTick(on: book.on),
                ),
              ),
            ),
          ),
          Expanded(
            child: Semantics(
              button: true,
              label: '只看${book.name}',
              excludeSemantics: true,
              child: InkWell(
                key: book.key,
                borderRadius: BorderRadius.circular(FlowRadius.segment),
                onTap: onOnly,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text.rich(
                          TextSpan(
                            text: book.name,
                            children: [
                              if (book.note case final note?)
                                TextSpan(
                                  text: '  $note',
                                  style: FlowText.caption.copyWith(
                                    color: t.ink2,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.body.copyWith(
                            color: t.ink,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: FlowSpace.x2),
                      Text(
                        alone ? '正在看' : '只看',
                        style: FlowText.bodySmall.copyWith(
                          color: alone ? t.ink2 : t.accent,
                          fontWeight: alone ? null : FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一个勾选框，只管画；能点的范围由外面给。
class FtTick extends StatelessWidget {
  const FtTick({required this.on, super.key});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return AnimatedContainer(
      duration: FlowMotion.of(context, FlowMotion.fast),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: on ? t.fill : t.fill.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(8),
        border: on ? null : Border.all(color: t.ink3, width: 1.5),
      ),
      child: on ? Icon(Icons.check_rounded, size: 18, color: t.onAccent) : null,
    );
  }
}
