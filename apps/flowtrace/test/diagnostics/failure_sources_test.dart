import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/core/network/api_client.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/diagnostics/problem.dart';
import 'package:flowtrace/data/diagnostics/problem_words.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/sync/sync_engine.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../data/local_repository_test.dart' show testSpace;
import '../data/snapshot_test.dart' show instance;
import '../data/sync_engine_test.dart'
    show emptyPull, receipt, scopeResponse, user;
import '../data/sync_store_test.dart'
    show client, edit, epoch, operationId, scope;

const request = '10000000-0000-4000-8000-000000000001';

void main() {
  group('a synchronization that fails', () {
    late AppDatabase db;
    late LocalRepository repo;
    late SyncEngine engine;
    final space = testSpace(user: user, instance: instance);

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      repo = LocalRepository(db);
      final store = SyncStore(repo);
      engine = SyncEngine(store);
      await repo.registerSpace(space);
      await store.configure(space, client, epoch);
      await store.applyPullPage(
        space,
        epoch,
        [],
        finalPage: true,
        checkpoint: {user: '0', scope: '0'},
      );
      await repo.saveEntityAndQueue(space, edit(1, 'x', action: 'create'));
    });
    tearDown(() => db.close());

    Future<Problem> failing(Map<String, Object? Function()> answers) async {
      await expectLater(
        engine.synchronize(
          SyncLease(
            space: space,
            clientId: client,
            epoch: epoch,
            isCurrent: () => true,
            request: (method, path, {body, bodyJson}) async {
              final answer = answers[path];
              if (answer != null) return answer()! as Map<String, Object?>;
              return path == '/sync/scopes'
                  ? scopeResponse()
                  : emptyPull(body!);
            },
          ),
        ),
        throwsA(anything),
      );
      expect(engine.step, isNull);
      return (await engine.diagnostics.problems(space)).single;
    }

    test('while uploading names the step and the request', () async {
      final problem = await failing({
        '/sync/push': () =>
            throw ApiFailure.server('internal_error', 500, requestId: request),
      });
      expect(problem.kind, ProblemKind.sync);
      expect((problem.step, problem.code), ('push', 'internal_error'));
      expect((problem.status, problem.requestId), (500, request));
    });

    test('while downloading keeps a lost permission by name', () async {
      final problem = await failing({
        '/sync/pull': () => throw ApiFailure.server('permission_changed', 409),
      });
      expect((problem.step, problem.code), ('pull', 'permission_changed'));
      expect(problem.reason, '你在账本里的权限变了');
    });

    test('on an answer it cannot read points into the code', () async {
      final problem = await failing({
        '/sync/push': () => {'results': 'not a list'},
      });
      expect((problem.step, problem.type), ('push', 'FormatException'));
      expect(problem.frames.first, startsWith('data/sync/sync_engine.dart:'));
    });

    test('is marked as over once it works again', () async {
      await failing({
        '/sync/scopes': () => throw const ApiFailure(
          'network_unavailable',
          '',
          offline: true,
          cause: 'timeout',
        ),
      });
      await engine.synchronize(
        SyncLease(
          space: space,
          clientId: client,
          epoch: epoch,
          isCurrent: () => true,
          request: (method, path, {body, bodyJson}) async => switch (path) {
            '/sync/scopes' => scopeResponse(),
            '/sync/push' => receipt(),
            _ => emptyPull(body!),
          },
        ),
      );
      final problem = (await engine.diagnostics.problems(space)).single;
      expect((problem.kind, problem.code), (ProblemKind.network, 'timeout'));
      expect(problem.resolved, isNotNull);
    });

    test(
      'for one refused change is kept, and does not stop the rest',
      () async {
        await engine.synchronize(
          SyncLease(
            space: space,
            clientId: client,
            epoch: epoch,
            isCurrent: () => true,
            request: (method, path, {body, bodyJson}) async => switch (path) {
              '/sync/scopes' => scopeResponse(),
              '/sync/push' => {
                'results': [
                  {
                    'operation_id': operationId(1),
                    'status': 'rejected',
                    'error': {'code': 'bill_not_yours', 'http_status': 409},
                  },
                ],
              },
              _ => emptyPull(body!),
            },
          ),
        );
        final problem = (await engine.diagnostics.problems(space)).single;
        expect(problem.kind, ProblemKind.rejected);
        expect(problem.code, 'bill_not_yours');
        expect(problem.operationId, operationId(1));
        expect(problem.resolved, isNull);
      },
    );
  });

  group('a request without an answer', () {
    final server = ServerAddress.parse('https://example.test');
    Future<(ApiFailure, ApiRequestMetadata)> send(
      Future<http.StreamedResponse> Function() answer,
    ) async {
      ApiRequestMetadata? seen;
      final api = ApiClient(
        MockClient.streaming((_, _) => answer()),
        timeout: const Duration(milliseconds: 30),
      );
      try {
        await api.request(
          server,
          'GET',
          '/books',
          onMetadata: (value) => seen = value,
        );
      } on ApiFailure catch (error) {
        return (error, seen!);
      }
      throw StateError('Expected a failure');
    }

    test('says why, under the code callers already handle', () async {
      final cases = {
        'timeout': () => Completer<http.StreamedResponse>().future,
        'unreachable': () async => throw http.ClientException('no route'),
        'interrupted': () async => http.StreamedResponse(
          Stream.error(http.ClientException('cut off')),
          200,
        ),
      };
      for (final MapEntry(:key, :value) in cases.entries) {
        final (error, metadata) = await send(value);
        expect(error.code, 'network_unavailable');
        expect(error.offline, isTrue);
        expect(error.cause, key);
        expect(metadata.failure, key);
      }
    });

    test('and a refusal carries its code to the activity', () async {
      final (_, metadata) = await send(
        () async => http.StreamedResponse(
          Stream.value(utf8.encode('{"error":{"code":"book_leaving"}}')),
          409,
        ),
      );
      expect((metadata.status, metadata.failure), (409, 'book_leaving'));
    });
  });
}
