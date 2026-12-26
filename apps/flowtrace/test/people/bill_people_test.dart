import 'dart:convert';

import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/people/bill_people.dart';
import 'package:flowtrace/data/people/people_controller.dart';
import 'package:flowtrace/data/people/people_models.dart';
import 'package:flowtrace/domain/attribution/attribution.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

void main() {
  late PeopleBench bench;
  setUp(() async => bench = await PeopleBench.open());
  tearDown(() => bench.close());

  LedgerEntity bill(LedgerView view, String note) =>
      PeopleBench.bill(view, note);

  test('算不算我花的、谁能改、该叫什么', () async {
    final view = await bench.view(), who = await bench.people();
    BillReach reach(String note) => who.reach(bill(view, note));
    bool counts(String note) => who.counts(bill(view, note));
    String? payer(String note) {
      final one = bill(view, note);
      return who.payerName(who.payer(one), one.scopeId);
    }

    expect(who.on, isTrue);
    // 自己一个人的账本：人物付的也在我名下，标记决定算不算。
    expect((counts('羽绒服'), payer('羽绒服')), (true, '妈妈'));
    // 我付的。
    expect((counts('木工'), reach('木工')), (true, BillReach.all));
    // 阿宁付、阿宁记。
    expect((counts('灯具'), reach('灯具')), (false, BillReach.none));
    expect(who.keeper(bill(view, '灯具')), '阿宁');
    // 我记、阿宁付、阿宁接手了：我只能改备注。
    expect(reach('水管电线'), BillReach.notes);
    // 我记、阿宁付、还没接手。
    expect(reach('热水器'), BillReach.all);
    // 阿宁记成我付的，装修里我同意过。
    expect((counts('五金件'), who.claimed(bill(view, '五金件'))), (true, true));
    // 合租里我还没说过同不同意。
    expect((counts('牛奶鸡蛋'), who.claimed(bill(view, '牛奶鸡蛋'))), (false, true));
    // 金额改过的看得出来。
    expect(who.amended(bill(view, '保洁')), isTrue);
    expect(who.amended(bill(view, '窗帘')), isFalse);
    // 没写谁付的归记的人管；别人的人物写清是谁的。
    expect((payer('开关面板'), reach('木门定金')), (null, BillReach.none));
    expect(payer('冰箱定金'), '爸爸（阿宁的）');
    expect(who.waits(bill(view, '拖把')), isTrue);
    expect(who.waits(bill(view, '热水器')), isFalse);
  });

  test('没错、不是我付的：就是普通的改账，排队等同步', () async {
    var view = await bench.view();
    await bench.app.ledger.saveBatch(bench.space, [
      payerWrite(bill(view, '五金件'), Payer.member(MadeUp.me)),
      payerWrite(bill(view, '窗帘'), const Payer.unknown()),
    ]);
    view = await bench.view();
    final who = await bench.people();
    expect(who.claimed(bill(view, '五金件')), isFalse);
    expect(who.of(bill(view, '五金件'))!.confirmed, isTrue);
    expect(who.of(bill(view, '五金件'))!.recordedBy, MadeUp.ning);
    expect(who.counts(bill(view, '窗帘')), isFalse);
    expect(who.reach(bill(view, '窗帘')), BillReach.none);
    expect(bill(view, '窗帘').pending, isTrue);
    final sent = [
      for (final op in await bench.app.repository.pending(bench.space))
        (jsonDecode(op.operationJson) as Map)['payload'] as Map,
    ];
    expect(sent.map((payload) => (payload['payer'] as Map)['kind']).toSet(), {
      'member',
      'unknown',
    });
    // 之后的表单没提付款人，也不能丢掉还没同步的那个。
    final again = bill(view, '窗帘');
    await bench.app.ledger.save(
      bench.space,
      entityType: 'bill',
      entityId: again.id,
      scopeId: again.scopeId,
      payload: {...again.editablePayload!, 'note': '窗帘和杆'}..remove('payer'),
    );
    view = await bench.view();
    expect(bill(view, '窗帘').payload['payer'], {'kind': 'unknown'});
  });

  test('付款人和账户对不上、转账写了付款人，都不收', () async {
    Future<void> save(Map<String, Object?> more) => bench.app.ledger.save(
      bench.space,
      entityType: 'bill',
      scopeId: MadeUp.deco,
      payload: {
        'book_id': MadeUp.deco,
        'bill_type': 'expense',
        'money': Money('CNY', 2, BigInt.from(100)).toJson(),
        'business_date': '2026-12-26',
        'business_timezone': 'Asia/Shanghai',
        ...more,
      },
    );
    final wechat = MadeUpWorld.account('wechat');
    final ning = Payer.member(MadeUp.ning).toJson();
    Matcher fails(String code) =>
        throwsA(isA<DomainError>().having((error) => error.code, 'code', code));
    await expectLater(
      save({'account_id': wechat, 'payer': ning}),
      fails('payer.account_mismatch'),
    );
    await expectLater(
      save({
        'bill_type': 'transfer',
        'from_account_id': wechat,
        'to_account_id': MadeUpWorld.account('cash'),
        'payer': ning,
      }),
      fails('payer.not_allowed'),
    );
    await save({'payer': ning});
  });

  test('我付的 + 别人付的 = 所有人；人员信息变了马上重算', () async {
    final view = await bench.view();
    final reading = await LedgerReportingService(
      bench.app.repository,
    ).watchReading(bench.space).first;
    BigInt spent(LedgerLens lens) => LensReading(reading, lens)
        .reports([
          (query: lens.query('2026-10-01', '2027-01-01'), category: null),
        ])
        .single
        .totals!
        .expense
        .minor;
    final lens = bench.app.lens;
    expect(lens.of(view)!.mixed, isTrue);
    expect(lens.of(view)!.who, MadeUp.me); // 全选时默认我付的。
    final mine = spent(lens.of(view)!);
    lens.count(everyone: true);
    final all = spent(lens.of(view)!);
    expect(lens.of(view)!.counts, isNull);
    final who = await bench.people();
    final others = spent(
      LedgerLens(
        view,
        books: view.books,
        counts: (bill) => !who.counts(bill),
        who: 'others',
      ),
    );
    expect(mine + others, all);

    await lens.only(view, MadeUp.deco); // 单看一本一起记的，默认所有人。
    expect(lens.of(view)!.who, isNull);
    await lens.only(view, MadeUp.home);
    expect((lens.of(view)!.mixed, lens.of(view)!.counts), (false, null));

    await lens.only(view, MadeUp.flat);
    lens.count(everyone: false);
    final before = spent(lens.of(view)!);
    await bench.app.people.act(
      (source) => source.setMine(MadeUp.flat, proxy: true),
    );
    expect(spent(lens.of(view)!) - before, BigInt.from(10400 + 7300));
  });

  test('断网时用本机存着的；离开的账本不再出现', () async {
    final people = PeopleController(
      bench.app.repository,
      source: bench.source..offline = true,
    );
    await people.load(bench.space);
    expect(people.book(MadeUp.deco)!.inside, hasLength(2));
    expect(people.persons.map((p) => p.name), containsAll(['妈妈', '爸爸']));
    final gone = people.book(MadeUp.flat)!.departures.single;
    expect(people.departed(gone.id)!.map((b) => b.note), contains('披萨'));
    bench.source.offline = false;
    await people.act(
      (source) => source.leave(
        MadeUp.flat,
        LeaveReturn(madeId(700), name: '合租', create: true),
      ),
    );
    expect(people.book(MadeUp.flat), isNull);
    people.dispose();
  });

  test('退出时哪些账跟我走', () async {
    final view = await bench.view(), who = await bench.people();
    final goes = {
      for (final bill in view.bills)
        if (bill.scopeId == MadeUp.deco && goesWithMe(who, bill))
          bill.payload['note'],
    };
    // 我付的、别人替我记的、我记的人物付和没写的。
    expect(goes, containsAll(['木工', '洗碗机', '美缝剂', '开关面板', '五金件']));
    // 阿宁付的，不管谁记的，都留下。
    expect(goes.intersection({'热水器', '灯具', '冰箱定金'}), isEmpty);
  });

  test('服务器没声明时，一切照旧', () async {
    final plain = await PeopleBench.open(features: const {});
    final view = await plain.view(), who = await plain.people();
    expect(who.on, isFalse);
    expect(view.bills.every(who.counts), isTrue);
    expect(plain.app.lens.of(view)!.mixed, isFalse);
    expect(plain.app.lens.of(view)!.who, isNull);
    await plain.close();
  });
}
