import 'dart:convert';
import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/data/ledger/ledger_batch.dart';
import 'package:flowtrace/data/ledger/ledger_query.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'query_fixtures.dart';

void main() {
  late QueryFixture f;
  setUp(() async {
    f = QueryFixture();
    await f.seed();
  });
  tearDown(() => f.close());
  Future<BillDeleteUndo> remove(String id) async {
    final plan = await f.batch.preview(
      f.space,
      ids: [id],
      action: BillBatchAction.delete,
    );
    expect(plan.canConfirm, isTrue);
    return f.batch.deleteWithUndo(f.space, plan);
  }

  Future<String> create(String id) => f.ledger.save(
    f.space,
    entityType: 'bill',
    entityId: id,
    scopeId: qBook,
    payload: {
      'bill_type': 'expense',
      'money': qmoney('850'),
      'business_date': '2026-12-20',
      'business_timezone': 'Asia/Shanghai',
      'note': '新建账单',
      'account_id': qCash,
    },
  );
  test(
    'deletion is immediate but not frozen until undo expires; original attachments, links, and balance survive',
    () async {
      final before = await f.entity(qa);
      final old = await f.ledger.read(f.space);
      final ticket = await remove(qa);
      expect((await f.entity(qa)).deleted, isTrue);
      expect(await f.sync.nextPush(f.space), isNull);
      await f.batch.undoDelete(f.space, ticket, isCurrent: () => true);
      final after = await f.entity(qa);
      expect(after.deleted, isFalse);
      expect(after.editablePayload, before.editablePayload);
      expect(after.payload['attachment_ids'], [qid(42)]);
      expect(
        (await f.ledger.read(f.space)).balances[qCash]!.value!.toJson(),
        old.balances[qCash]!.value!.toJson(),
      );
      expect(await f.local.pending(f.space), isEmpty);
      await expectLater(
        f.batch.undoDelete(f.space, ticket, isCurrent: () => true),
        throwsA(isA<DomainError>()),
      );
    },
  );
  test('revocation, changed identity and frozen delete refuse undo', () async {
    final ticket = await remove(qc);
    await expectLater(
      f.batch.undoDelete(f.space, ticket, isCurrent: () => false),
      throwsA(isA<DomainError>()),
    );
    await f.roles(role: 'viewer');
    await expectLater(
      f.batch.undoDelete(f.space, ticket, isCurrent: () => true),
      throwsA(isA<DomainError>()),
    );
    await f.roles();
    final op = (await f.local.pending(f.space)).single;
    await f.local.writeSetting(billUndoKey(f.space, op.operationId), '0');
    final frozen = await f.sync.nextPush(f.space);
    expect(frozen?.operationId, op.operationId);
    await expectLater(
      f.batch.undoDelete(f.space, ticket, isCurrent: () => true),
      throwsA(isA<DomainError>()),
    );
    expect((await f.entity(qc)).deleted, isTrue);
    expect(
      (await f.local.pending(f.space)).single.frozenRequestJson,
      frozen!.body,
    );
  });
  test(
    'save undo works after push starts without modifying the frozen request',
    () async {
      final id = qid(200), op = await create(id);
      final frozen = await f.sync.nextPush(f.space);
      await f.batch.undoCreation(f.space, id, op, isCurrent: () => true);
      expect((await f.entity(id)).deleted, isTrue);
      final pending = await f.local.pending(f.space);
      expect(pending.first.frozenRequestJson, frozen!.body);
      expect(jsonDecode(pending.last.operationJson)['action'], 'delete');
      expect(pending.last.predecessorId, op);
    },
  );
  test('a later edit cannot be removed by an earlier save undo', () async {
    final id = qid(201), op = await create(id);
    await f.ledger.save(
      f.space,
      entityType: 'bill',
      scopeId: qBook,
      entityId: id,
      payload: {...(await f.entity(id)).editablePayload!, 'note': '后来修改'},
    );
    await expectLater(
      f.batch.undoCreation(f.space, id, op, isCurrent: () => true),
      throwsA(isA<DomainError>()),
    );
    expect((await f.entity(id)).payload['note'], '后来修改');
  });
  test(
    'search within a batch keeps only the selected IDs in results and totals',
    () async {
      final view = await f.ledger.read(f.space);
      final result = queryBills(view, withinIds: {qa});
      expect(result.ids, [qa]);
      expect(result.totalsByCurrency.length, 1);
      expect(result.totalsByCurrency['CNY']!.count, 1);
      expect(queryBills(view, withinIds: {}).bills, isEmpty);
    },
  );
}
