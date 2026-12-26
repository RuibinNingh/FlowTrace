import 'package:drift/native.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/people/bill_people.dart';
import 'package:flowtrace/data/people/people_source.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_people.dart';
import '../../tool/made_up_world.dart';

/// 小满登录着，五本账都同步好了；[source] 是内存里的假服务器。
final class PeopleBench {
  PeopleBench._(this.app, this.source);
  final AppController app;
  final MadeUpPeople source;
  DataSpace get space => app.space!;

  static Future<PeopleBench> open({Set<String>? features}) async {
    final db = AppDatabase(NativeDatabase.memory());
    final space = DataSpace(
      server: ServerAddress.parse('https://flowtrace.example.test'),
      serverInstanceId: madeId(999),
      userId: MadeUp.me,
    );
    final world = MadeUpWorld(db, space);
    await world.seed();
    final source = features == null
        ? MadeUpPeople(world)
        : MadeUpPeople(world, features: features);
    final app = AppController(db, peopleSource: source)
      ..space = space
      ..loading = false;
    await app.preferences.initialize();
    await app.people.load(space);
    await app.lens.load(space);
    return PeopleBench._(app, source);
  }

  Future<LedgerView> view() => app.ledger.read(space);
  Future<BillPeople> people() async => app.people.of(await view(), space);

  static LedgerEntity bill(LedgerView view, String note) =>
      view.find('bill', MadeUpWorld.bill(note))!;

  Future<void> close() async {
    app.dispose();
    await app.database.close();
  }
}

/// 一期的能力，缺一样时看页面怎么退回去。
const everyFeature = {
  PeopleFeature.profiles,
  PeopleFeature.equal,
  PeopleFeature.people,
  PeopleFeature.attribution,
  PeopleFeature.leave,
};

/// 真的数据库和动画交替走一会儿；`pumpAndSettle` 等不到数据库。
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> close(WidgetTester tester, PeopleBench bench) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await settle(tester);
  await tester.runAsync(bench.close);
}
