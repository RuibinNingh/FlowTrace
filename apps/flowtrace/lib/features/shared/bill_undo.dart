import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../ui/ui.dart';

/// Use the navigator above the editor, since the toast outlives its route.
void showBillUndo(
  BuildContext context,
  AppController app,
  DataSpace space,
  String message,
  Future<void> Function(bool Function() current) undo,
) {
  final navigator = Navigator.of(context);
  final owner = app.identity, generation = owner?.sessionGeneration;
  bool current() =>
      navigator.mounted &&
      !app.switchingSpace &&
      app.space?.id == space.id &&
      app.identity == owner &&
      owner?.sessionGeneration == generation &&
      !(app.protection.supported && app.protection.locked);
  if (!current()) return;
  showFtToast(
    context,
    message,
    action: '撤销',
    onAction: () async {
      if (!current()) return;
      try {
        await undo(current);
        if (navigator.mounted && current()) {
          showFtToast(navigator.context, '已撤销');
        }
      } catch (_) {
        if (navigator.mounted && current()) {
          showFtToast(navigator.context, '这笔账单的状态已变化，请回到流水核对。');
        }
      }
    },
  );
}
