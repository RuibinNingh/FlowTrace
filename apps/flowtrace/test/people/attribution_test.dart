import 'package:flowtrace/domain/attribution/attribution.dart';
import 'package:flutter_test/flutter_test.dart';

import '../domain/fixture_support.dart';

Set<String>? _some(Object? raw) =>
    raw == 'everyone' ? null : {...(raw! as List).cast<String>()};

void main() {
  final cases = loadLedgerFixture('attribution-cases.json');

  test('谁能改：和服务器同一份样本', () {
    for (final raw in cases['bill_rights'] as List) {
      final row = (raw as Map).cast<String, Object?>();
      final rights = billRights(
        members: (row['members']! as Map).cast<String, bool>(),
        privateOwners: {?row['private_account_owner'] as String?},
        payer: row['payer'] as String?,
        confirmed: row['payer_confirmed']! as bool,
        recordedBy: row['recorded_by'] as String?,
      );
      expect(rights.money, _some(row['money']), reason: '${row['name']}');
      expect(rights.notes, _some(row['notes']), reason: '${row['name']}');
    }
  });

  test('算不算到名下：和服务器同一份样本', () {
    for (final raw in cases['proxy_consent'] as List) {
      final row = (raw as Map).cast<String, Object?>();
      DateTime? time(String key) => DateTime.tryParse('${row[key]}');
      expect(
        countsForPayer(
          confirmed: row['confirmed']! as bool,
          consent: row['consent']! as String,
          cutoff: time('cutoff'),
          payerSetAt: time('payer_set_at'),
        ),
        row['counts'],
        reason: '$row',
      );
    }
  });

  group('还没同步的账，付款人先按服务器的规则写', () {
    const me = 'me', ning = 'ning';
    final at = DateTime.utc(2026, 12, 26), old = DateTime.utc(2026, 12, 1);
    BillAttribution write({
      BillAttribution? before,
      Payer? submitted,
      String? owner,
      bool alone = false,
      String type = 'expense',
    }) => attributionAfterWrite(
      billType: type,
      me: me,
      created: before == null,
      at: at,
      before: before,
      submitted: submitted,
      accountOwner: owner,
      alone: alone,
    );
    final waiting = BillAttribution(
      payer: const Payer.member(me),
      payerSetAt: old,
      recordedBy: ning,
    );

    test('新记的', () {
      expect(write(alone: true).payer, const Payer.member(me));
      expect(write().payer, isNull);
      final own = write(owner: me, submitted: const Payer.member(me));
      expect((own.payer, own.confirmed), (const Payer.member(me), true));
      final hers = write(submitted: const Payer.member(ning));
      expect((hers.confirmed, hers.recordedBy), (false, me));
      expect(write(type: 'transfer', owner: me).payer, isNull);
      expect(
        write(submitted: const Payer.person('mom')).payer,
        const Payer.person('mom'),
      );
    });

    test('改自己名下的就算接手；写成没写就退出自己的统计', () {
      final taken = write(before: waiting);
      expect((taken.confirmed, taken.payerSetAt), (true, old));
      final wrong = write(before: waiting, submitted: const Payer.unknown());
      expect((wrong.payer, wrong.confirmed), (const Payer.unknown(), false));
      expect((wrong.payerSetAt, wrong.recordedBy), (at, ning));
    });

    test('拿掉私人账户，付款人还是原来的主人', () {
      final before = BillAttribution(
        payer: const Payer.member(me),
        confirmed: true,
        payerSetAt: old,
        recordedBy: me,
      );
      expect(write(before: before).payer, const Payer.member(me));
    });
  });

  test('读写一来一回不变，不认识的付款人不猜', () {
    final value = BillAttribution(
      payer: const Payer.person('p'),
      payerSetAt: DateTime.utc(2026, 12),
      recordedBy: 'a',
      moneyEditedAt: DateTime.utc(2026, 12, 3),
    );
    expect(BillAttribution.tryParse(value.toJson())!.toJson(), value.toJson());
    expect(Payer.tryParse({'kind': 'group', 'id': 'x'}), isNull);
    expect(BillAttribution.tryParse(null), isNull);
  });
}
