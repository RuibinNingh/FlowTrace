import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_models.dart';
import '../../ui/ui.dart';
import 'entry_page.dart';
import 'entry_preview.dart';

/// 打开记一笔。手机是一整页，电脑是浮在当前页面右上角的卡片。
///
/// 没记就离开时，内容留成草稿，并给一次“接着写”的机会。
Future<bool?> openEntry(
  BuildContext context, {
  required AppController app,
  required DataSpace space,
  required String bookId,
  LedgerEntity? existing,
  LedgerDraft? draft,
  String? initialBusinessDate,
  String initialType = 'expense',
  String? initialAccountId,
  ValueNotifier<EntryPreview?>? preview,
}) {
  final navigator = Navigator.of(context);
  final behind = FtGlassSource.maybeOf(context);
  bool current() =>
      navigator.mounted && app.space?.id == space.id && !app.switchingSpace;

  Future<bool?> open(LedgerDraft? draft) async {
    String? kept;
    final page = EntryPage(
      app: app,
      space: space,
      bookId: draft?.bookId ?? bookId,
      existing: existing,
      draft: draft,
      initialBusinessDate: initialBusinessDate,
      initialType: initialType,
      initialAccountId: initialAccountId,
      behind: behind,
      preview: preview,
      onKept: (id) => kept = id,
    );
    final saved = await navigator.push<bool>(
      FlowLayout.isWide(navigator.context)
          ? _CardRoute(page)
          : MaterialPageRoute<bool>(
              fullscreenDialog: true,
              builder: (_) => page,
            ),
    );
    preview?.value = null;
    final id = kept;
    if (saved == true || id == null || !current()) return saved;
    final over = navigator.context;
    if (over.mounted) {
      showFtToast(
        over,
        '这笔还没记，先放在草稿里',
        action: '接着写',
        onAction: () async {
          final drafts = await app.ledger.watchDrafts(space).first;
          final found = drafts.where((d) => d.id == id).firstOrNull;
          if (found != null && current()) await open(found);
        },
      );
    }
    return saved;
  }

  return open(draft);
}

/// 不挡住后面的流水：正在写的这笔会先画在那里。
class _CardRoute extends PageRouteBuilder<bool> {
  _CardRoute(Widget page)
    : super(
        opaque: false,
        transitionDuration: FlowMotion.base,
        reverseTransitionDuration: FlowMotion.fast,
        pageBuilder: (_, _, _) => page,
        transitionsBuilder: (context, animation, _, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          final eased = CurvedAnimation(
            parent: animation,
            curve: FlowMotion.ease,
          );
          return FadeTransition(
            opacity: eased,
            child: ScaleTransition(
              scale: Tween<double>(begin: .97, end: 1).animate(eased),
              alignment: Alignment.topRight,
              child: child,
            ),
          );
        },
      );
}
