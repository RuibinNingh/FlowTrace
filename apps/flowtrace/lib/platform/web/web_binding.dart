import 'dart:ui' show ViewFocusEvent;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Semantics can focus the new page title synchronously during a browser
/// reload, while Flutter is still detaching the previous loading view. Wait
/// for that frame to finish before traversing the focus tree. Keep ordinary
/// keyboard events synchronous and never replay a superseded focus change.
final class FlowTraceWebBinding extends WidgetsFlutterBinding {
  int _revision = 0;

  @override
  void handleViewFocusChanged(ViewFocusEvent event) {
    final revision = ++_revision;
    if (schedulerPhase == SchedulerPhase.persistentCallbacks) {
      addPostFrameCallback((_) {
        if (revision == _revision) super.handleViewFocusChanged(event);
      });
      return;
    }
    super.handleViewFocusChanged(event);
  }
}
