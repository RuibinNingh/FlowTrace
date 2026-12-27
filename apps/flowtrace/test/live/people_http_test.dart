import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/core/network/api_client.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/core/network/platform_client.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/people/bill_people.dart';
import 'package:flowtrace/data/people/people_controller.dart';
import 'package:flowtrace/data/people/people_models.dart';
import 'package:flowtrace/data/sync/snapshot_protocol.dart';
import 'package:flowtrace/data/sync/sync_engine.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/domain/attribution/attribution.dart';
import 'package:flowtrace/features/identity/identity_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import '../identity/identity_controller_test.dart' show MemoryVault;

const _uuid = Uuid();
Map<String, Object?> _yuan(int yuan) => {
  'currency': 'CNY',
  'currency_scale': 2,
  'amount_minor': '${yuan * 100}',
};

/// 一台登录着的设备：真的本机库、真的请求。
final class _Phone {
  _Phone(this.name, this.password) {
    db = AppDatabase(NativeDatabase.memory());
    identity = IdentityController(
      repository: LocalRepository(db),
      api: ApiClient(createPlatformClient()),
      vault: MemoryVault(),
      isWeb: false,
      allowLocalHttp: true,
      deviceName: 'people-live-$name',
    );
    app = AppController(db, identity: identity);
  }
  final String name;
  String password;
  late final AppDatabase db;
  late final IdentityController identity;
  late final AppController app;

  /// 不带图片存放处的同步，别的和应用里一样。
  late final engine = SyncEngine(SyncStore(app.repository));
  DataSpace get space => app.space!;
  String get me => space.userId;
  PeopleController get people => app.people;

  static Future<_Phone> open(Map config, String name) async {
    final account = (config['accounts'] as Map)[name] as Map;
    final phone = _Phone(name, account['password'] as String);
    await phone.app.setServerAddress(config['server'] as String);
    await phone.identity.signIn(username: name, password: phone.password);
    while (phone.app.switchingSpace ||
        phone.app.space?.id != phone.identity.accountSpace?.id) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await phone.app.lens.load(phone.space);
    await phone.sync();
    return phone;
  }

  /// 应用里的一轮：同步账，再问一次人。
  Future<SyncReport> sync() async {
    final report = await engine.synchronize(SyncLease.capture(identity));
    await people.load(space);
    return report;
  }

  Future<LedgerView> view() => app.ledger.read(space);
  Future<BillPeople> who() async => people.of(await view(), space);
  Future<bool> sees(String id) async =>
      (await view()).bills.any((bill) => bill.id == id);
  Future<LedgerEntity> bill(String id) async =>
      (await view()).find('bill', id)!;

  Future<void> write(
    String type,
    String id,
    Map<String, Object?> payload, {
    String? book,
  }) => app.ledger.save(
    space,
    entityType: type,
    scopeId: book ?? me,
    entityId: id,
    payload: payload,
  );

  Future<String> spend(
    String book,
    int yuan, {
    Payer? payer,
    String? account,
    String note = '',
  }) async {
    final id = _uuid.v4();
    await write('bill', id, {
      'bill_type': 'expense',
      'money': _yuan(yuan),
      'business_date': '2026-12-20',
      'business_timezone': 'Asia/Shanghai',
      'book_id': book,
      'account_id': account,
      'category_id': null,
      'note': note,
      'flags': {'exclude_from_statistics': false, 'exclude_from_budget': false},
      'payer': (payer ?? Payer.member(me)).toJson(),
    }, book: book);
    return id;
  }

  /// 改一笔，不管页面让不让。
  Future<void> amend(String id, Map<String, Object?> change) async {
    final bill = await this.bill(id);
    await write('bill', id, {
      ...bill.editablePayload ??
          {...bill.payload, 'preserve_hidden_financial_links': true},
      ...change,
    }, book: bill.scopeId);
  }

  /// 花了多少：[books] 为空时看全部账本；[everyone] 时算所有人的。
  Future<int> spent({Set<String>? books, bool everyone = false}) async {
    final reading = await LedgerReportingService(
      app.repository,
    ).watchReading(space).first;
    final view = await this.view(), who = people.of(view, space);
    final lens = LedgerLens(
      view,
      books: [
        for (final book in view.books)
          if (books == null || books.contains(book.id)) book,
      ],
      counts: everyone ? null : who.counts,
      who: everyone ? null : me,
    );
    final report = LensReading(reading, lens).reports([
      (query: lens.query('2026-10-01', '2027-02-01'), category: null),
    ]).single;
    expect(report.available, isTrue, reason: report.issues.join(', '));
    return (report.totals!.expense.minor ~/ BigInt.from(100)).toInt();
  }

  Future<int> balance(String account) async {
    final value = (await view()).balances[account]!;
    expect(value.available, isTrue, reason: value.issue);
    return (value.value!.minor ~/ BigInt.from(100)).toInt();
  }

  Future<void> close() async {
    try {
      if (identity.online) await identity.signOut();
    } finally {
      app.dispose();
      await db.close();
    }
  }
}

Matcher _refused(String code) =>
    throwsA(isA<ApiFailure>().having((e) => e.code, 'code', code));

/// 等搬账做完。正搬着时同步到一半会失去权限，应用里自己会再来一次。
Future<void> _until(Future<bool> Function() done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 40));
  while (true) {
    try {
      if (await done()) return;
    } on ApiFailure catch (failure) {
      if (!const {
        'scope_forbidden',
        'permission_changed',
        'group_pending',
        'group_pull_collected',
        'group_unavailable',
      }.contains(failure.code)) {
        rethrow;
      }
    }
    if (DateTime.now().isAfter(deadline)) throw StateError('等不到');
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

void main() {
  final file = Platform.environment['FLOWTRACE_PEOPLE_QA_FILE'];
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test(
    '三个账号走一遍：拉人、代记、谁能改、请离开、退出、勾销、创建的人离开、人情、最近变动、注销',
    () async {
      final config = jsonDecode(await File(file!).readAsString()) as Map;
      if (Uri.parse(config['server'] as String).host != '127.0.0.1') {
        throw StateError('只在本机的隔离服务上跑');
      }
      final man = await _Phone.open(config, 'xiaoman');
      final ning = await _Phone.open(config, 'aning');
      final jie = await _Phone.open(config, 'ajie');
      final all = [man, ning, jie];
      addTearDown(() async {
        for (final phone in all) {
          await phone.close();
        }
      });
      Future<void> sync([List<_Phone>? some]) async {
        // 先都传上去，再都取回来。
        for (final phone in [...some ?? all, ...some ?? all]) {
          final report = await phone.sync();
          expect((report.conflicts, report.pending), (0, 0));
        }
      }

      Future<String> account(_Phone phone, int yuan) async {
        final id = _uuid.v4();
        await phone.write('account', id, {
          'name': '储蓄卡',
          'kind': 'cash',
          'opening': _yuan(yuan),
          'include_in_net_assets': true,
          'hidden': false,
        });
        return id;
      }

      // 5. 一个人记的账，共享以后我花的一分不差。
      final deco = _uuid.v4();
      await man.identity.authorizedRequest(
        'POST',
        '/books',
        body: {'id': deco, 'name': '装修'},
      );
      await man.sync();
      final card = await account(man, 10000);
      final wood = await man.spend(deco, 800, account: card, note: '木工');
      await man.spend(deco, 60, note: '五金');
      await sync([man]);
      expect(await man.spent(), 860);
      expect(
        (await man.who()).payer(await man.bill(wood)),
        Payer.member(man.me),
      );

      // 2. 只有一个人时邀请马上能用；有别人时要另一位点头。
      final first = await man.people.act((source) => source.invite(deco));
      expect(first.waiting, isFalse);
      expect(first.link, endsWith('/#/join/${first.code}'));
      final look = await ning.people.source!.preview(first.code);
      expect(
        (look.bookName, look.inviter, look.already),
        ('装修', 'xiaoman', false),
      );
      expect(await ning.people.source!.join(first.code), deco);
      await sync();
      expect(await man.spent(), 860);
      expect(await ning.spent(), 0);
      expect(await ning.spent(books: {deco}, everyone: true), 860);

      final second = await man.people.act((source) => source.invite(deco));
      expect(second.waiting, isTrue);
      expect((await jie.people.source!.preview(second.code)).waiting, isTrue);
      await expectLater(
        jie.people.source!.join(second.code),
        _refused('book_invite_waiting'),
      );
      await ning.sync();
      final ask = ning.people.book(deco)!.requests.single;
      expect((ask.kind, ask.by), ('invite', man.me));
      await expectLater(
        man.people.source!.answer(deco, ask.id, approve: true),
        _refused('request_approver_required'),
      );
      await ning.people.act(
        (source) => source.answer(deco, ask.id, approve: true),
      );
      await jie.people.source!.join(second.code);
      await sync();
      expect(man.people.book(deco)!.inside, hasLength(3));

      // 3. 代记：没同意前不算，同意后算；点“不是我付的”就退出。
      final lamp = await man.spend(
        deco,
        300,
        payer: Payer.member(ning.me),
        note: '灯',
      );
      await sync();
      var who = await ning.who();
      expect(who.claimed(await ning.bill(lamp)), isTrue);
      expect(await ning.spent(), 0);
      expect((await man.who()).waits(await man.bill(lamp)), isTrue);
      await ning.people.act((source) => source.setMine(deco, proxy: true));
      expect(await ning.spent(), 300);
      final wrong = await man.spend(deco, 50, payer: Payer.member(ning.me));
      await sync();
      expect(await ning.spent(), 350);
      await ning.app.ledger.saveBatch(ning.space, [
        payerWrite(await ning.bill(lamp), Payer.member(ning.me)),
        payerWrite(await ning.bill(wrong), const Payer.unknown()),
      ]);
      await sync();
      expect(await ning.spent(), 300);
      who = await man.who();
      expect(who.of(await man.bill(lamp))!.confirmed, isTrue);
      expect(who.payerName(who.payer(await man.bill(wrong)), deco), isNull);

      // 4. 接手以后我只能改备注；硬改金额会被拒绝，放弃后照常同步。
      expect(who.reach(await man.bill(lamp)), BillReach.notes);
      expect(who.reach(await man.bill(wrong)), BillReach.all);
      expect((await jie.who()).reach(await jie.bill(wrong)), BillReach.none);
      await man.amend(lamp, {'note': '客厅灯'});
      await sync();
      expect((await ning.bill(lamp)).payload['note'], '客厅灯');
      await man.amend(lamp, {'money': _yuan(1)});
      expect((await man.sync()).conflicts, 1);
      final conflict = (await man.engine.store.conflicts(man.space)).single;
      expect(conflict.code, 'bill_not_yours');
      final refused = (await man.app.repository.pending(
        man.space,
      )).singleWhere((op) => op.operationId == conflict.operationId);
      final now = await man.engine.currentForConflict(
        SyncLease.capture(man.identity),
        refused,
      );
      await man.engine.store.acceptServerVersion(
        man.space,
        conflict.operationId,
        decodeSyncEvent(now['event']),
      );
      await sync();
      expect(
        ((await man.bill(lamp)).payload['money'] as Map)['amount_minor'],
        '30000',
      );

      // 人物：别人看到的是谁的谁；自己标的只有自己知道。
      final mom = await man.people.addPerson('妈妈');
      await man.people.editPerson(mom, linked: (ning.me,));
      await expectLater(
        man.people.addPerson('妈妈'),
        _refused('person_name_in_use'),
      );
      final fridge = await man.spend(deco, 2000, payer: Payer.person(mom));
      await sync();
      who = await ning.who();
      expect(
        who.payerName(who.payer(await ning.bill(fridge)), deco),
        '妈妈（xiaoman的）',
      );
      await expectLater(
        man.people.removePerson(mom),
        _refused('person_in_use'),
      );
      expect(ning.people.persons, isEmpty);

      // 10. 各人的、人物付的、没写的、等同意的，加起来等于总数。
      final fan = await jie.spend(deco, 120, note: '风扇');
      await sync();
      expect(await jie.spent(), 120);
      expect(await man.spent(), 860);
      expect(
        await man.spent(books: {deco}, everyone: true),
        860 + 300 + 120 + 2000 + 50,
      );

      // 资料。
      await man.people.rename('小满');
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAAMElEQVR4nA3HMQEAMAwCQTQxR8nPiEBJlERge9tJaFDRIQkPLj78kyElR3522LLHPl67D/FLsKQXAAAAAElFTkSuQmCC',
      );
      try {
        await man.people.setAvatar(Uint8List.fromList(png));
      } on ApiFailure catch (failure) {
        fail('头像没传上去：${failure.code}');
      }
      await sync([ning]);
      expect((await ning.who()).user(man.me, deco), '小满');
      expect(ning.people.face(man.me), isNull); // 先问一次，取到再画。
      await _until(() async => ning.people.face(man.me) != null);
      await man.people.removeAvatar();
      expect(man.people.profile!.avatarVersion, isNull);
      await expectLater(
        man.people.source!.changePassword(
          now: 'not-the-password',
          next: 'a-new-password-1',
        ),
        _refused('password_incorrect'),
      );
      expect(
        await man.people.source!.changePassword(
          now: man.password,
          next: 'a-new-password-1',
        ),
        0,
      );

      // 2. 请丙离开：自己点头没用，另一位点头后才走，账回到其个人账本。
      await man.people.act((source) => source.askToRemove(deco, jie.me));
      await sync();
      final kick = ning.people.book(deco)!.requests.single;
      expect((kick.removes, kick.subject), (true, jie.me));
      expect(jie.people.book(deco)!.requests, hasLength(1));
      await ning.people.act(
        (source) => source.answer(deco, kick.id, approve: true),
      );
      await _until(() async {
        await man.sync();
        return man.people.book(deco)!.departures.any((gone) => gone.done);
      });
      await sync();
      expect(jie.people.book(deco), isNull);
      expect(await jie.spent(), 120);
      expect((await jie.bill(fan)).scopeId, isNot(deco));
      expect(await man.sees(fan), isFalse);
      var left = man.people.snapshots(deco, await man.view());
      expect(left.single.bill.note, '风扇');
      expect((await man.who()).user(jie.me, deco), 'ajie（已退出）');
      expect(await man.spent(books: {deco}, everyone: true), 3210);
      await expectLater(
        man.people.source!.askToRemove(deco, ning.me),
        _refused('book_removal_impossible'),
      );

      // 6. 阿宁退出：花的不变，留下快照；之后再改，这边不变。
      final purse = await account(ning, 5000);
      final desk = await ning.spend(deco, 400, account: purse, note: '书桌');
      await sync([ning, man]);
      expect((await ning.spent(), await ning.balance(purse)), (700, 4600));
      final ahead = await ning.people.source!.leaving(deco);
      expect(ahead.count, 2);
      expect(ahead.totals.single.money.minor, BigInt.from(70000));
      final home = _uuid.v4();
      await ning.people.act(
        (source) =>
            source.leave(deco, LeaveReturn(home, name: '装修', create: true)),
      );
      await _until(() async {
        await ning.sync();
        return ning.people.book(deco) == null;
      });
      await sync([ning, man]);
      expect((await ning.spent(), await ning.balance(purse)), (700, 4600));
      expect((await ning.bill(desk)).scopeId, home);
      await ning.amend(desk, {'note': '改过了', 'money': _yuan(450)});
      await sync([ning, man]);
      expect(await ning.balance(purse), 4550);
      left = man.people.snapshots(deco, await man.view());
      expect(left, hasLength(3));
      final kept = left.singleWhere((one) => one.bill.billId == desk).bill;
      expect((kept.note, kept.money.minor), ('书桌', BigInt.from(40000)));
      expect(await man.spent(books: {deco}, everyone: true), 2910 - 0);
      expect(await man.spent(), 860 + 0);

      // 7. 再请回来，这次一笔勾销：密码不对不动，对了以后余额不变。
      final again = await man.people.act((source) => source.invite(deco));
      expect(again.waiting, isFalse);
      await ning.people.source!.join(again.code);
      await sync([man, ning]);
      final bed = await ning.spend(deco, 1000, account: purse, note: '床');
      await sync([man, ning]);
      expect((await ning.spent(), await ning.balance(purse)), (1750, 3550));
      await expectLater(
        ning.people.source!.leave(deco, const LeaveWipe('not-the-password')),
        _refused('password_incorrect'),
      );
      await ning.people.act(
        (source) => source.leave(deco, LeaveWipe(ning.password)),
      );
      await _until(() async {
        await ning.sync();
        return ning.people.book(deco) == null;
      });
      await sync([man, ning]);
      expect((await ning.spent(), await ning.balance(purse)), (750, 3550));
      expect(await ning.sees(bed), isFalse);
      expect(
        man.people
            .snapshots(deco, await man.view())
            .map((one) => one.bill.note),
        contains('床'),
      );

      // 8. 创建的人离开：剩下的人照样能改设置、拉人，最后能删。
      final last = await man.people.act((source) => source.invite(deco));
      await ning.people.source!.join(last.code);
      await sync([man, ning]);
      final before = (await man.spent(), await man.balance(card));
      await man.people.act(
        (source) => source.leave(
          deco,
          LeaveReturn(_uuid.v4(), name: '装修', create: true),
        ),
      );
      await _until(() async {
        await man.sync();
        return man.people.book(deco) == null;
      });
      await sync([man, ning]);
      expect((await man.spent(), await man.balance(card)), before);
      final book = (await ning.view()).find('book', deco)!;
      await ning.app.ledger.save(
        ning.space,
        entityType: 'book',
        scopeId: deco,
        entityId: deco,
        payload: {...book.payload, 'name': '老房子'},
      );
      await sync([ning]);
      expect((await ning.view()).find('book', deco)!.name, '老房子');
      final more = await ning.people.act((source) => source.invite(deco));
      expect(more.waiting, isFalse);
      await ning.people.act((source) => source.withdrawInvite(deco, more.id));
      await expectLater(
        ning.people.source!
            .leaving(deco)
            .then(
              (_) =>
                  ning.people.source!.leave(deco, LeaveReturn(home, name: '')),
            ),
        _refused('book_last_member'),
      );

      // 人情：不进账，别人也不知道；对方同意以后才写得上是谁。
      final spentBefore = await man.spent();
      await man.people.saveFavor(
        Favor(
          id: _uuid.v4(),
          person: mom,
          theyHelped: true,
          what: '帮忙看了三天猫',
          day: '2026-12-21',
          amount: Money.fromJson(_yuan(500)),
        ),
      );
      await sync([man, ning]);
      expect(man.people.favors.values.single.what, '帮忙看了三天猫');
      expect(ning.people.favors, isEmpty);
      expect(await man.spent(), spentBefore);
      final friend = await man.people.addPerson('阿杰');
      final know = await man.people.source!.askToKnow(friend);
      expect(know.link, endsWith('/#/know/${know.code}'));
      await expectLater(
        man.people.source!.acceptKnow(know.code),
        _refused('person_link_own'),
      );
      expect((await jie.people.source!.previewKnow(know.code)).name, '小满');
      await jie.people.source!.acceptKnow(know.code);
      await expectLater(
        ning.people.source!.previewKnow(know.code),
        _refused('person_link_expired'),
      );
      await sync([man]);
      expect(
        man.people.persons
            .singleWhere((person) => person.id == friend)
            .linkedUserId,
        jie.me,
      );
      expect((await jie.people.source!.knownBy()).single.name, '小满');

      // 最近变动：一起记时谁动了什么都看得到；误删的只能由管它的人找回来一次。
      final back = await ning.people.act((source) => source.invite(deco));
      await man.people.source!.join(back.code);
      await sync([man, ning]);
      final paint = await man.spend(deco, 90, account: card, note: '油漆');
      await sync([man, ning]);
      final had = (await man.spent(), await man.balance(card));
      await man.amend(paint, {'money': _yuan(95)});
      await man.sync();
      await man.amend(paint, {'money': _yuan(90)});
      await man.sync();
      await man.app.ledger.delete(man.space, await man.bill(paint));
      await sync([man, ning]);
      expect(await ning.sees(paint), isFalse);
      expect(await man.balance(card), had.$2 + 90);
      var told = await ning.people.source!.news(deco);
      expect(told.items.take(4).map((one) => one.kind), [
        'bill.deleted',
        'bill.changed',
        'bill.changed',
        'bill.added',
      ]);
      expect(told.items.first.by, man.me);
      expect(told.items.first.canRestore, isFalse);
      expect('${told.items.map((one) => one.data)}', isNot(contains(card)));
      await expectLater(
        ning.people.source!.restoreBill(deco, paint),
        _refused('bill_not_yours'),
      );
      expect(
        (await man.people.source!.news(deco)).items.first.canRestore,
        isTrue,
      );
      final found = await man.people.source!.restoreBill(deco, paint);
      expect(await man.people.source!.restoreBill(deco, paint), found);
      await sync([man, ning]);
      expect((await man.spent(), await man.balance(card)), had);
      expect(await ning.sees(found), isTrue);
      expect(
        (await ning.who()).payer(await ning.bill(found)),
        Payer.member(man.me),
      );
      told = await ning.people.source!.news(deco);
      expect(told.items.first.kind, 'bill.restored');

      // 注销要等 30 天。没到期以前什么都不变，还能反悔。
      final others = (await ning.spent(), await ning.balance(purse));
      final plan = await man.people.source!.closing();
      expect((plan.blocked, plan.days), (null, 30));
      expect(plan.books.singleWhere((one) => one.id == deco).erased, isFalse);
      final gone = man.me; // 登出以后就不是这个编号了。
      const secret = 'a-new-password-1';
      await expectLater(
        man.people.source!.closeAccount(username: 'aning', password: secret),
        _refused('close_name_mismatch'),
      );
      Future<void> leave() async {
        final due = await man.people.source!.closeAccount(
          username: 'xiaoman',
          password: secret,
        );
        expect(due.difference(DateTime.now()).inHours, closeTo(30 * 24, 1));
        await expectLater(
          man.people.source!.profile(),
          throwsA(isA<ApiFailure>()),
        );
      }

      Future<ClosePending> pending() async {
        try {
          await man.identity.signIn(username: 'xiaoman', password: secret);
        } on ClosePending catch (error) {
          return error;
        }
        fail('等注销的账号登录进来了');
      }

      final mine = (await man.spent(), await man.balance(card));
      await leave();
      await sync([ning]);
      expect(
        ning.people.book(deco)!.member(gone)?.state,
        isNot(MemberState.closed),
      );
      expect((await ning.spent(), await ning.balance(purse)), others);
      final asked = await pending();
      await man.identity.keepAccount(
        username: 'xiaoman',
        password: secret,
        closing: asked.closing,
      );
      while (man.app.switchingSpace ||
          man.app.space?.id != man.identity.accountSpace?.id) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(man.me, gone);
      await sync([man, ning]);
      expect((await man.spent(), await man.balance(card)), mine);

      // 再申请一次，等到期：我的账带走，别人的钱和花销一分不动，名字也不留。
      await leave();
      expect((await pending()).closing, isNot(asked.closing));
      final elapse = File('${config['run']}/elapse')..writeAsStringSync('');
      await _until(() async => !elapse.existsSync());
      await _until(() async {
        await ning.sync();
        if (ning.people.book(deco)!.member(gone)?.state != MemberState.closed) {
          return false;
        }
        // 退出后就显示已注销。随后清理共享历史还会让下载中的分页失效。
        await sync([ning]);
        return true;
      });
      expect((await ning.spent(), await ning.balance(purse)), others);
      expect(await ning.sees(found), isFalse);
      expect((await ning.who()).user(gone, deco), '已注销的人');
      expect(
        ning.people
            .snapshots(deco, await ning.view())
            .map((one) => one.bill.note),
        contains('油漆'),
      );
      expect(
        (await ning.people.source!.news(deco)).items.first.kind,
        'member.closed',
      );
      await expectLater(
        man.identity.signIn(username: 'xiaoman', password: secret),
        throwsA(isA<ApiFailure>()),
      );
    },
    skip: file == null ? '要由 tests/e2e/people/isolated.py 起服务' : false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
