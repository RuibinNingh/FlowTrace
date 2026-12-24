import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/ledger/ledger_models.dart';
import '../../domain/search/bill_search.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';

/// A tag that will be created together with the bill.
typedef NewTag = ({String name, String color});

/// Tags of one book that a bill can use; groups are not selectable.
List<LedgerEntity> entryTags(LedgerView view, String bookId) => [
  for (final tag in view.allTags)
    if (tag.scopeId == bookId && tag.payload['kind'] != 'group') tag,
];

/// The existing tag with this name, ignoring case and surrounding spaces.
LedgerEntity? tagNamed(LedgerView view, String bookId, String name) {
  final wanted = foldSearchText(name.trim());
  final same = [
    for (final tag in entryTags(view, bookId))
      if (foldSearchText(tag.name.trim()) == wanted) tag,
  ];
  return same.where((tag) => !tag.effectiveArchived).firstOrNull ??
      same.firstOrNull;
}

/// 记账页的标签行：先是已选的，再是最近常用的。正在输入 `#文字` 时换成候选。
class EntryTagBar extends StatefulWidget {
  const EntryTagBar({
    required this.view,
    required this.bookId,
    required this.note,
    required this.selected,
    required this.created,
    required this.canCreate,
    required this.onToggle,
    required this.onCreate,
    required this.onHash,
    super.key,
  });
  final LedgerView view;
  final String bookId;
  final TextEditingController note;
  final Set<String> selected;
  final Map<String, NewTag> created;
  final bool canCreate;

  /// 选中或取消一个已有标签；[HashWord] 是备注里要一起去掉的 `#文字`。
  final void Function(String id, HashWord? hash) onToggle;
  final void Function(String name, HashWord? hash) onCreate;

  /// 点“＋标签”：在备注里开始输入 `#`。
  final VoidCallback onHash;

  @override
  State<EntryTagBar> createState() => _EntryTagBarState();
}

class _EntryTagBarState extends State<EntryTagBar> {
  LedgerView? _counted;
  Map<String, int> _uses = const {};

  /// How often each tag was used in this book's latest 300 tagged bills.
  int _used(String id) {
    if (!identical(_counted, widget.view)) {
      _counted = widget.view;
      final tagged = <(String, List<Object?>)>[];
      for (final bill in widget.view.bills) {
        final payload = bill.payload;
        final tags = payload['tag_ids'] as List? ?? const [];
        if (tags.isNotEmpty) {
          tagged.add((payload['business_date'] as String? ?? '', tags));
        }
      }
      tagged.sort((a, b) => b.$1.compareTo(a.$1));
      final uses = <String, int>{};
      for (final (_, tags) in tagged.take(300)) {
        for (final id in tags.cast<String>()) {
          uses.update(id, (n) => n + 1, ifAbsent: () => 1);
        }
      }
      _uses = uses;
    }
    return _uses[id] ?? 0;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.note,
    builder: (context, _) {
      final tags = entryTags(widget.view, widget.bookId);
      final order = {for (var i = 0; i < tags.length; i++) tags[i].id: i};
      tags.sort((a, b) {
        final used = _used(b.id).compareTo(_used(a.id));
        return used != 0 ? used : order[a.id]!.compareTo(order[b.id]!);
      });
      final value = widget.note.value;
      // While an input method is still composing, the word is not final.
      final hash =
          value.selection.isCollapsed &&
              (!value.composing.isValid || value.composing.isCollapsed)
          ? hashWordAt(value.text, value.selection.baseOffset)
          : null;
      final suggestions = hash == null
          ? const <Widget>[]
          : _suggest(tags, hash);
      return FtChipRow(
        key: const Key('entry-tags'),
        children: suggestions.isEmpty ? _usual(tags) : suggestions,
      );
    },
  );

  List<Widget> _suggest(List<LedgerEntity> tags, HashWord hash) {
    final word = foldSearchText(hash.word);
    final matching = [
      for (final tag in tags)
        if (!widget.selected.contains(tag.id) &&
            foldSearchText(tag.name).contains(word) &&
            // Archived tags only come back when their name is being typed.
            (!tag.effectiveArchived || word.isNotEmpty && widget.canCreate))
          tag,
    ];
    // A longer name must not hide the exact one.
    matching.sort(
      (a, b) => (foldSearchText(a.name) == word ? 0 : 1).compareTo(
        foldSearchText(b.name) == word ? 0 : 1,
      ),
    );
    final known =
        tagNamed(widget.view, widget.bookId, hash.word) != null ||
        widget.created.values.any((tag) => foldSearchText(tag.name) == word);
    return [
      for (final tag in matching.take(12))
        FtTagChip(
          tag.name,
          key: ValueKey('entry-tag-pick-${tag.id}'),
          color: tag.payload['color'] as String?,
          note: tag.effectiveArchived ? '恢复并使用' : null,
          onTap: () => widget.onToggle(tag.id, hash),
        ),
      if (widget.canCreate && !known && word.isNotEmpty && word.length <= 80)
        FtTagChip(
          '新建「${hash.word}」',
          key: const Key('entry-tag-create'),
          create: true,
          onTap: () => widget.onCreate(hash.word, hash),
        ),
    ];
  }

  List<Widget> _usual(List<LedgerEntity> tags) {
    final byId = {for (final tag in tags) tag.id: tag};
    return [
      for (final id in widget.selected)
        FtTagChip(
          byId[id]?.name ?? widget.created[id]?.name ?? '原有标签',
          key: ValueKey('entry-tag-$id'),
          color:
              byId[id]?.payload['color'] as String? ??
              widget.created[id]?.color,
          selected: true,
          onTap: () => widget.onToggle(id, null),
        ),
      for (final tag
          in tags
              .where(
                (tag) =>
                    !tag.effectiveArchived && !widget.selected.contains(tag.id),
              )
              .take(math.max(3, 8 - widget.selected.length)))
        FtTagChip(
          tag.name,
          key: ValueKey('entry-tag-${tag.id}'),
          color: tag.payload['color'] as String?,
          onTap: () => widget.onToggle(tag.id, null),
        ),
      if (tags.isNotEmpty || widget.canCreate)
        FtTagChip(
          '标签',
          key: const Key('entry-tag-add'),
          create: true,
          onTap: widget.onHash,
        ),
    ];
  }
}
