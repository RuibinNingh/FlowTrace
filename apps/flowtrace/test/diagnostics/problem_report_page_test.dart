import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/diagnostics/problem.dart';
import 'package:flowtrace/data/diagnostics/report_saver.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/features/diagnostics/problem_report_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late AppController app;
  String? name, text;
  var outcome = ReportSaved.saved;

  Future<void> open(WidgetTester tester) async {
    db = AppDatabase(NativeDatabase.memory());
    app = AppController(db);
    name = text = null;
    outcome = ReportSaved.saved;
    addTearDown(() async {
      app.dispose();
      await db.close();
    });
  }

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ProblemReportPage(
          app: app,
          version: () async => '0.6.0+13',
          save: (file, bytes) async {
            name = file;
            text = utf8.decode(bytes);
            return outcome;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('works without an account and exports a file with the note', (
    tester,
  ) async {
    await open(tester);
    await show(tester);
    expect(find.text('没有出过问题'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('report-note')), '一直转圈');
    await tester.tap(find.byKey(const Key('export-report')));
    await tester.pumpAndSettle();
    expect(name, startsWith('flowtrace-report-'));
    expect(text, contains('版本 0.6.0+13'));
    expect(text, contains('用户说明：一直转圈'));
    expect(find.text('报告存好了'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a crash is told in plain words, with nothing technical', (
    tester,
  ) async {
    await open(tester);
    app.pageOpened('stats');
    app.reportCrash(StateError('PRIVATE'), StackTrace.current, rendering: true);
    await tester.pump();
    await app.diagnostics.problem(
      null,
      kind: ProblemKind.sync,
      step: 'push',
      error: ApiFailure.server('internal_error', 500),
    );
    await show(tester);
    expect(find.text('页面出错'), findsOneWidget);
    expect(find.textContaining('还没恢复'), findsWidgets);
    await tester.tap(find.text('页面出错'));
    await tester.pumpAndSettle();
    expect(find.text('统计'), findsOneWidget);
    for (final technical in [
      'StateError',
      'internal_error',
      '.dart',
      'PRIVATE',
    ]) {
      expect(find.textContaining(technical), findsNothing);
    }
    await tester.tap(find.byKey(const Key('export-report')));
    await tester.pumpAndSettle();
    expect(text, contains('StateError'));
    expect(text, contains('internal_error'));
    expect(text, isNot(contains('PRIVATE')));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a failed save says so and leaves copying', (tester) async {
    await open(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ProblemReportPage(
          app: app,
          version: () async => null,
          save: (_, _) async => throw StateError('disk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export-report')));
    await tester.pumpAndSettle();
    expect(find.textContaining('没有存下来'), findsOneWidget);
    expect(find.byKey(const Key('copy-report')), findsOneWidget);
  });
}
