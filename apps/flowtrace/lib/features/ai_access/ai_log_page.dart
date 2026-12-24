import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/ai_access/ai_access.dart';
import '../../ui/ui.dart';
import 'ai_labels.dart';

/// 「操作记录」：每次写入一条，7 天内可以整次撤销。
class AiLogPage extends StatefulWidget {
  const AiLogPage({required this.app, required this.ai, super.key});
  final AppController app;
  final AiAccess ai;
  @override
  State<AiLogPage> createState() => _AiLogPageState();
}

class _AiLogPageState extends State<AiLogPage> {
  final List<AiChange> _changes = [];
  final Map<String, String> _left = {};
  int? _next = 0;
  bool _loading = false;
  String? _undoing, _error;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    final offset = _next;
    if (_loading || offset == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.ai.changes(offset: offset);
      if (!mounted) return;
      setState(() {
        // New entries push old ones onto the next page.
        final seen = {for (final change in _changes) change.id};
        _changes.addAll(page.changes.where((c) => !seen.contains(c.id)));
        _next = page.next;
      });
    } catch (error) {
      if (mounted) setState(() => _error = aiFailureText(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh(String id) async {
    final fresh = await widget.ai.change(id);
    if (!mounted) return;
    setState(() {
      final index = _changes.indexWhere((change) => change.id == id);
      if (index >= 0) _changes[index] = fresh;
    });
  }

  Future<void> _expand(AiChange change) async {
    try {
      await _refresh(change.id);
    } catch (error) {
      if (mounted) showFtToast(context, aiFailureText(error));
    }
  }

  Future<void> _undo(AiChange change) async {
    if (_undoing != null) return;
    setState(() => _undoing = change.id);
    try {
      final result = await widget.ai.undo(change.id);
      if (!mounted) return;
      final skipped = result.items.where((item) => !item.undone).toList();
      final lost = result.items.fold(0, (sum, item) => sum + item.lostImages);
      final reason = skipped.map((item) => item.message).nonNulls.firstOrNull;
      if (skipped.isEmpty) {
        _left.remove(change.id);
      } else {
        _left[change.id] = '${skipped.length} 项没有撤销。${reason ?? '请核对后再试。'}';
      }
      showFtToast(
        context,
        [
          skipped.isEmpty
              ? '已撤销，账本恢复到操作前'
              : skipped.length == result.items.length
              ? '没有撤销，内容保持不变'
              : '撤销了 ${result.items.length - skipped.length} 项，${skipped.length} 项没有动',
          if (lost > 0) '$lost 张图片已被清理，找不回来',
        ].join('；'),
      );
      unawaited(widget.app.autoSync.syncNow());
      await _refresh(change.id);
    } catch (error) {
      if (mounted) showFtToast(context, aiFailureText(error));
    } finally {
      if (mounted) setState(() => _undoing = null);
    }
  }

  Widget _entry(AiChange change, DateTime now) {
    final t = context.ft;
    final small = FlowText.captionSmall.copyWith(color: t.ink2);
    final lines = aiChangeLines(change, widget.app.preferences.value);
    final hidden = change.itemCount - change.items.length;
    final undone = change.undoneCount == change.itemCount;
    final state = undone
        ? '已撤销'
        : change.canUndo
        ? null
        : change.undoUntil.isBefore(now)
        ? '超过 7 天'
        : '不能撤销';
    return Container(
      key: ValueKey('ai-change-${change.id}'),
      padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  aiChangeTitle(change),
                  style: FlowText.body.copyWith(color: t.ink),
                ),
                Text(
                  '${aiTime(change.createdAt, now)} · ${change.keyName}',
                  style: small,
                ),
                if (lines.isNotEmpty) const SizedBox(height: FlowSpace.x1),
                for (final line in lines)
                  Text(
                    line,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: small.copyWith(fontFeatures: FlowText.tabular),
                  ),
                if (hidden > 0)
                  FtTextAction(
                    '还有 $hidden 项',
                    onPressed: () => _expand(change),
                  ),
                if (_left[change.id] case final reason?)
                  Text(reason, style: small.copyWith(color: t.danger)),
              ],
            ),
          ),
          const SizedBox(width: FlowSpace.x3),
          if (state == null)
            FtButton.quiet(
              '撤销',
              key: ValueKey('ai-undo-${change.id}'),
              busy: _undoing == change.id,
              onPressed: _undoing == null ? () => _undo(change) : null,
            )
          else
            Text(state, style: small),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return ListenableBuilder(
      listenable: widget.app.preferences,
      builder: (context, _) => FtPage(
        title: '操作记录',
        listKey: const Key('ai-log-list'),
        children: [
          if (_error != null)
            FtBanner(
              danger: true,
              message: _error!,
              action: '重试',
              onAction: _more,
            ),
          if (_changes.isEmpty && _next == null)
            const FtEmpty(title: '还没有记录', message: 'AI 改动账本后，会在这里列出来。')
          else if (_changes.isNotEmpty)
            FtGroup(
              children: [for (final change in _changes) _entry(change, now)],
            ),
          if (_next != null && _error == null)
            Padding(
              padding: ftPagePadding(context, top: FlowSpace.x4),
              child: FtButton.quiet(
                _loading ? '正在读取…' : '更早的记录',
                key: const Key('ai-log-more'),
                busy: _loading,
                onPressed: _more,
              ),
            ),
        ],
      ),
    );
  }
}
