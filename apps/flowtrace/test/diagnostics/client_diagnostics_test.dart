import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/diagnostics/client_diagnostics.dart';
import 'package:flowtrace/data/diagnostics/failure_trace.dart';
import 'package:flowtrace/data/diagnostics/problem.dart';
import 'package:flowtrace/data/diagnostics/problem_report.dart';
import 'package:flowtrace/data/diagnostics/problem_words.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flutter_test/flutter_test.dart';

const request = '10000000-0000-4000-8000-000000000001';
const secret = 'PRIVATE_NOTE_87654321';

void main() {
  late AppDatabase db;
  late LocalRepository local;
  late ClientDiagnostics diagnostics;
  late DateTime now;
  final space = DataSpace(
    server: ServerAddress.parse('http://127.0.0.1:18080'),
    serverInstanceId: 'diagnostics-fixture',
    userId: 'synthetic-user',
  );

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    local = LocalRepository(db);
    now = DateTime.utc(2027, 1, 1, 8);
    diagnostics = ClientDiagnostics(local, now: () => now);
  });
  tearDown(() => db.close());

  Future<void> cycle() async {
    for (var i = 0; i < 2; i++) {
      await diagnostics.recordQuietly(
        space,
        'http_response',
        category: 'sync',
        method: 'GET',
        status: 200,
        requestId: request,
        durationMs: 20,
      );
    }
    await diagnostics.recordQuietly(space, 'sync_completed', category: 'sync');
  }

  test('hours of successful sync are a few lines and keep a failure', () async {
    await diagnostics.problem(
      space,
      kind: ProblemKind.sync,
      step: 'push',
      error: ApiFailure.server('internal_error', 500, requestId: request),
      stack: StackTrace.current,
    );
    for (var minute = 0; minute < 150; minute++) {
      now = now.add(const Duration(minutes: 1));
      await cycle();
    }
    final activity = await diagnostics.read(space);
    expect(activity, hasLength(2));
    expect(activity.first['count'], 300);
    expect(activity.first['request_id'], isNull);
    // A restart reads the same thing back.
    final again = ClientDiagnostics(local, now: () => now);
    final problem = (await again.problems(space)).single;
    expect(problem.code, 'internal_error');
    expect(problem.status, 500);
    expect(problem.requestId, request);
    expect(problem.step, 'push');
    expect(problem.reason, '服务器处理时出错');
  });

  test('codes nobody listed in advance are kept, sentences are not', () async {
    for (final code in ['permission_changed', 'group_pull_failed', 'new_one']) {
      await diagnostics.problem(space, kind: ProblemKind.sync, code: code);
    }
    await diagnostics.problem(
      space,
      kind: ProblemKind.sync,
      step: secret,
      code: 'Alice $secret',
      page: '/join/$secret',
      field: secret,
    );
    final problems = await diagnostics.problems(space);
    expect(problems.map((p) => p.code).nonNulls, hasLength(3));
    expect(
      jsonEncode([for (final p in problems) p.toJson()]),
      isNot(contains(secret)),
    );
  });

  test(
    'a repeated failure is one problem that remembers when it stopped',
    () async {
      final failure = ApiFailure.server('internal_error', 503);
      for (var i = 0; i < 100; i++) {
        now = now.add(const Duration(seconds: 10));
        await diagnostics.problem(
          space,
          kind: ProblemKind.sync,
          step: 'check',
          error: failure,
        );
      }
      var problem = (await diagnostics.problems(space)).single;
      expect(problem.count, 100);
      expect(problem.resolved, isNull);
      expect(problem.advice, isNotNull);
      now = now.add(const Duration(minutes: 1));
      await diagnostics.resolved(space, {ProblemKind.sync});
      problem = (await diagnostics.problems(space)).single;
      expect(problem.resolved, now);
      expect(problem.advice, isNull);
      // Failing again is not shown as recovered.
      now = now.add(const Duration(minutes: 1));
      await diagnostics.problem(
        space,
        kind: ProblemKind.sync,
        step: 'check',
        error: failure,
      );
      problem = (await diagnostics.problems(space)).single;
      expect(problem.count, 101);
      expect(problem.resolved, isNull);
      await diagnostics.resolved(space, {ProblemKind.sync});
      expect((await diagnostics.problems(space)).single.resolved, isNotNull);
    },
  );

  test(
    'a layout failing on every frame is counted, not written each time',
    () async {
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(milliseconds: 16));
        await diagnostics.problem(
          space,
          kind: ProblemKind.page,
          step: 'render',
          error: StateError(secret),
          page: 'stats',
        );
      }
      final problem = (await diagnostics.problems(space)).single;
      expect(problem.count, 60);
      expect(problem.type, 'StateError');
      expect(problem.page, 'stats');
    },
  );

  test('timeouts and an unreachable server are different problems', () async {
    for (final cause in ['timeout', 'unreachable', 'timeout']) {
      now = now.add(const Duration(days: 2));
      await diagnostics.problem(
        space,
        kind: ProblemKind.sync,
        step: 'check',
        error: ApiFailure(
          'network_unavailable',
          '',
          offline: true,
          cause: cause,
        ),
      );
    }
    final problems = await diagnostics.problems(space);
    expect(problems.map((p) => p.kind).toSet(), {ProblemKind.network});
    expect(problems.map((p) => p.code), ['timeout', 'unreachable']);
    expect(problems.first.count, 2);
  });

  test('moving to another account is not a problem', () async {
    expect(
      await diagnostics.problem(
        space,
        kind: ProblemKind.sync,
        error: const ApiFailure('identity_changed', ''),
      ),
      isFalse,
    );
    expect(await diagnostics.problems(space), isEmpty);
  });

  test(
    'accounts are apart; failures before signing in show for everyone',
    () async {
      final other = DataSpace(
        server: space.server,
        serverInstanceId: space.serverInstanceId,
        userId: 'another-user',
      );
      await diagnostics.problem(space, kind: ProblemKind.sync, code: 'mine');
      await diagnostics.problem(null, kind: ProblemKind.request, code: 'early');
      expect((await diagnostics.problems(other)).single.code, 'early');
      expect((await diagnostics.problems(null)).single.code, 'early');
      expect(await diagnostics.problems(space), hasLength(2));
    },
  );

  test('a crash before signing in is found on the report page', () async {
    final drafts = DataSpace.provisional(space.server);
    await diagnostics.recordQuietly(drafts, 'page_opened', page: '/settings');
    await diagnostics.problem(
      drafts,
      kind: ProblemKind.program,
      error: StateError(secret),
      stack: StackTrace.current,
    );
    final found = (await diagnostics.problems(null)).single;
    expect(found.toJson()['type'], 'StateError');
    expect(found.toJson().toString(), isNot(contains(secret)));
    expect(await diagnostics.read(null), hasLength(1));
    expect(await diagnostics.problems(space), hasLength(1));
  });

  test('old and excess problems go, the newest stay', () async {
    for (var i = 0; i < 70; i++) {
      now = now.add(const Duration(hours: 1));
      await diagnostics.problem(space, kind: ProblemKind.sync, code: 'code_$i');
    }
    var problems = await diagnostics.problems(space);
    expect(problems, hasLength(ClientDiagnostics.maxProblems));
    expect(problems.first.code, 'code_69');
    now = now.add(const Duration(days: 31));
    problems = await diagnostics.problems(space);
    expect(problems, isEmpty);
  });

  test(
    'damaged storage and a closed database never disturb the caller',
    () async {
      for (final key in ['activity', 'problems']) {
        await local.writeSetting(
          'diagnostics.v2.${space.id}.$key',
          jsonEncode([
            {'event': 'sync_failed', 'time_utc': secret, 'kind': secret},
            secret,
          ]),
        );
      }
      expect(await diagnostics.problems(space), isEmpty);
      expect(await diagnostics.read(space), isEmpty);
      await local.writeSetting('diagnostics.v2.${space.id}.problems', 'broken');
      expect(
        await diagnostics.problem(space, kind: ProblemKind.sync, code: 'later'),
        isTrue,
      );
      await db.close();
      now = now.add(const Duration(minutes: 1));
      expect(
        await diagnostics.problem(space, kind: ProblemKind.sync, code: 'later'),
        isFalse,
      );
      expect(await diagnostics.recordQuietly(space, 'sync_completed'), isFalse);
      await diagnostics.resolved(space, {ProblemKind.sync});
      db = AppDatabase(NativeDatabase.memory());
    },
  );

  group('positions', () {
    test('are this app\'s own code, newest first, without the message', () {
      List<String>? frames;
      try {
        ServerAddress.parse(':://$secret');
      } catch (error, stack) {
        frames = failureFrames(stack);
        expect(failureType(error), isNot(contains(secret)));
      }
      expect(frames, isNotEmpty);
      expect(frames!.first, startsWith('core/config/server_address.dart:'));
      expect(frames.join(), isNot(contains(secret)));
    });

    test('of a Web release leave out the address', () {
      final frames = failureFrames(
        StackTrace.fromString(
          'Error\n    at Object.b (https://$secret.example/main.dart.js:120:45)\n'
          '    at c.d (https://$secret.example/main.dart.js:9:1)',
        ),
      );
      expect(frames, ['main.dart.js:120:45', 'main.dart.js:9:1']);
    });

    test('fall back to the framework when a layout breaks', () {
      final frames = failureFrames(
        StackTrace.fromString(
          '#0      RenderFlex.performLayout (package:flutter/src/rendering/flex.dart:1250:7)\n'
          '#1      _run (dart:async/zone.dart:1:1)',
        ),
      );
      expect(
        frames.single,
        'flutter/src/rendering/flex.dart:1250 RenderFlex.performLayout',
      );
    });

    test('common errors keep their names', () {
      expect(failureType(TimeoutException(secret)), 'TimeoutException');
      expect(failureType(const FormatException(secret)), 'FormatException');
    });
  });

  group('the exported file', () {
    ProblemReport report(
      List<Problem> problems, {
      List<Map<String, Object?>> activity = const [],
      Object? records,
      ServerNotes notes = ServerNotes.none,
    }) => ProblemReport(
      at: now,
      version: '0.6.0+13',
      platform: 'Windows',
      note: '记完一笔以后一直转圈',
      sync: '已同步',
      problems: problems,
      activity: activity,
      server: ProblemReport.parseServer(records),
      notes: notes,
    );

    test('says which step, why, and where on both sides', () async {
      await diagnostics.recordQuietly(space, 'page_opened', page: 'entry');
      await diagnostics.recordQuietly(space, 'change_saved');
      await diagnostics.problem(
        space,
        kind: ProblemKind.sync,
        step: 'push',
        error: ApiFailure.server('internal_error', 500, requestId: request),
        stack: StackTrace.current,
      );
      final text = report(
        await diagnostics.problems(space),
        activity: await diagnostics.read(space),
        notes: ServerNotes.included,
        records: [
          {
            'request_id': request,
            'event': 'request_failed',
            'route': '/api/v1/sync/push',
            'status_code': 500,
            'error_type': 'KeyError',
            'frames': ['sync/writer.py:188 apply_one', '中文 $secret'],
            'surprise': secret,
          },
          {'request_id': secret, 'error_type': 'Lost'},
        ],
      ).build();
      for (final expected in [
        '版本 0.6.0+13 · Windows',
        '用户说明：记完一笔以后一直转圈',
        '同步没有完成',
        '上传这台设备的改动',
        '服务器处理时出错',
        'HTTP 500 internal_error',
        request,
        'KeyError',
        'sync/writer.py:188 apply_one',
        '打开记一笔',
        '保存了改动',
      ]) {
        expect(text, contains(expected));
      }
      expect(text, isNot(contains(secret)));
      expect(text, isNot(contains(r'\n        ')));
      final machine = text
          .split('\n')
          .where((line) => line.startsWith('{'))
          .map((line) => jsonDecode(line) as Map)
          .toList();
      expect(machine.first['format'], 'flowtrace-problem-report-v2');
      expect((machine[1]['server'] as List).single['error_type'], 'KeyError');
    });

    test('is still useful when nothing ever failed', () {
      final text = report(const []).build();
      expect(text, contains('没有出过问题'));
      expect(
        report(const []).fileName,
        matches(r'^flowtrace-report-\d{8}-\d{6}\.txt$'),
      );
    });

    test('drops old activity before it drops a problem', () async {
      await diagnostics.problem(space, kind: ProblemKind.sync, code: 'kept');
      final row = {
        'time_utc': now.toIso8601String(),
        'event': 'sync_completed',
      };
      final text = report(
        await diagnostics.problems(space),
        activity: List.filled(20000, row),
      ).build();
      expect(utf8.encode(text).length, lessThan(ProblemReport.maxBytes));
      expect(text, contains('kept'));
      expect(text, contains('舍去了更早的'));
    });
  });
}
