import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/data/assets/asset_config_store.dart';
import 'package:flowtrace/data/assets/asset_days.dart';
import 'package:flowtrace/data/assets/asset_repository.dart';

import '../ledger/query_fixtures.dart';

void main() {
  late QueryFixture f;
  setUp(() async {
    f = QueryFixture();
    await f.seed();
  });
  tearDown(() => f.close());

  final wallet = qid(300), card = qid(301), undated = qid(302);
  Future<void> account(
    String id,
    String opening, {
    String kind = 'cash',
    String? from,
    bool counted = true,
  }) => f.ledger.save(
    f.space,
    entityType: 'account',
    scopeId: qUser,
    entityId: id,
    payload: {
      'name': '合成$kind',
      'kind': kind,
      'opening': qmoney(opening),
      'include_in_net_assets': counted,
      'hidden': false,
      'opening_date': from,
    },
  );
  Future<void> bill(String id, String day, Map<String, Object?> more) =>
      f.ledger.save(
        f.space,
        entityType: 'bill',
        scopeId: qBook,
        entityId: id,
        payload: {
          'book_id': qBook,
          'business_date': day,
          'business_timezone': 'Asia/Shanghai',
          ...more,
        },
      );
  Future<LocalAssetSnapshot> read(String today) => AssetRepository(
    f.ledger,
    AssetConfigStore(f.local),
  ).read(f.space, valuationDate: today);

  /// Only the accounts of the test count towards the total.
  Future<void> onlyMine() async {
    for (final id in [qCash, qBank, qUsd]) {
      final entity = (await f.ledger.read(f.space)).find('account', id)!;
      await f.ledger.save(
        f.space,
        entityType: 'account',
        scopeId: qUser,
        entityId: id,
        baseRevision: entity.revision,
        payload: {...entity.editablePayload!, 'include_in_net_assets': false},
      );
    }
  }

  test('each day is counted back exactly, with fees and both ends of a '
      'transfer, and an account joins the total on its opening date', () async {
    await onlyMine();
    await account(wallet, '9007199254740993', from: '2026-10-01');
    await account(card, '0', kind: 'credit_card', from: '2026-10-03');
    await bill(qid(310), '2026-10-02', {
      'bill_type': 'expense',
      'money': qmoney('100'),
      'account_id': wallet,
    });
    await bill(qid(311), '2026-10-04', {
      'bill_type': 'expense',
      'money': qmoney('5000'),
      'account_id': card,
    });
    await bill(qid(312), '2026-10-05', {
      'bill_type': 'credit_repayment',
      'money': qmoney('2000'),
      'from_account_id': wallet,
      'to_account_id': card,
      'fee': {
        'money': qmoney('7'),
        'account_id': wallet,
        'category_id': null,
        'flags': {
          'exclude_from_statistics': false,
          'exclude_from_budget': false,
        },
      },
    });
    final snapshot = await read('2026-10-06');
    final days = snapshot.days;
    expect(days.days.first, '2026-10-01');
    expect(days.days.last, '2026-10-06');
    final full = BigInt.parse('9007199254740993');
    BigInt less(int n) => full - BigInt.from(n);
    expect(days.account(wallet), [
      full,
      less(100),
      less(100),
      less(100),
      less(2107),
      less(2107),
    ]);
    expect(days.account(card), [
      null,
      null,
      BigInt.zero,
      BigInt.from(-5000),
      BigInt.from(-3000),
      BigInt.from(-3000),
    ]);
    expect(days.totals, [
      full,
      less(100),
      less(100),
      less(5100),
      less(5107),
      less(5107),
    ]);
    expect(days.totals.last, snapshot.totals.net!.minor);
    expect(AssetDays.runFrom(days.totals), 0);
  });

  test('a balance the movements do not add up to has no history', () async {
    // The fixture's confirmed balances leave its own bills out.
    final snapshot = await read('2026-10-22');
    expect(snapshot.ledger.movements[qCash]!.complete, isFalse);
    expect(snapshot.ledger.movements[qCash]!.list, isNotEmpty);
    expect(snapshot.days.account(qCash), isNull);
    expect(snapshot.days.totals, isEmpty);
  });

  test('without an opening date, or with a bill before it, nothing is guessed '
      'and the total has no line either', () async {
    await onlyMine();
    await account(wallet, '1000', from: '2026-10-01');
    await account(undated, '1000');
    await bill(qid(310), '2026-10-02', {
      'bill_type': 'expense',
      'money': qmoney('100'),
      'account_id': undated,
    });
    var days = (await read('2026-10-06')).days;
    expect(days.account(undated), isNull);
    expect(days.account(wallet), isNotNull);
    expect(days.totals, isEmpty);
  });

  test(
    'a bill dated later is part of right now, not of an earlier day',
    () async {
      await onlyMine();
      await account(wallet, '1000', from: '2026-10-01');
      await bill(qid(310), '2026-10-20', {
        'bill_type': 'expense',
        'money': qmoney('300'),
        'account_id': wallet,
      });
      final days = (await read('2026-10-03')).days;
      expect(days.account(wallet), [
        BigInt.from(1000),
        BigInt.from(1000),
        BigInt.from(700),
      ]);
    },
  );
}
