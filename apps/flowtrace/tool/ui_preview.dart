// Synthetic UI acceptance entry point. Never connects to an API or opens the
// normal application database. Production builds continue to use lib/main.dart.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/core/network/api_client.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/features/identity/identity_controller.dart';

import 'made_up_people.dart';
import 'made_up_world.dart';
import 'preview_host_native.dart'
    if (dart.library.js_interop) 'preview_host_web.dart';
import 'preview_server.dart';
import 'preview_steps.dart';

String _id(int n) => '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';

const _categories = [
  '餐饮 早餐 午餐 晚餐 咖啡 外卖 聚餐',
  '交通 地铁 公交 打车 火车 加油',
  '购物 衣服 数码 家具 美妆',
  '日用 超市 清洁 宠物',
  '居住 房租 水电 物业',
  '娱乐 电影 游戏 演出 旅行',
  '通讯 话费 宽带',
  '医疗 看病 买药 体检',
  '人情 礼物 红包 请客',
  '学习 书 课程 考试',
  '工资',
  '奖金',
  '红包',
  '理财',
  '其他',
];

/// 每行：日 分类 备注 金额 账户。
const _months = [
  '''
1 4 房租 2800 3
1 1 高铁票 326 1
2 5 古镇门票 80 0
2 0 本帮菜 214 2
3 4 民宿两晚 688 2
3 0 小吃街 63 0
4 1 打车 41.5 1
5 1 高铁票 326 1
6 3 超市 88.6 1
7 0 早餐 8 0
8 0 午饭 26 0
8 6 话费充值 50 1
9 0 咖啡 18 0
10 10 10月工资 12000 3
10 0 晚饭 37 0
12 1 地铁 4 1
13 0 午饭 25 0
15 2 跑鞋 529 2
16 0 外卖 33 0
17 5 音乐会 380 2
18 0 早午餐 56 0
20 1 地铁 4 1
21 0 午饭 27 0
22 7 洗牙 160 1
24 0 烤肉 198 2
25 3 猫粮 119 1
27 0 咖啡 19 0
28 0 午饭 24 0
30 1 打车 26 1
31 5 万圣节聚会 145 0''',
  '''
1 4 房租 2800 3
1 1 地铁 4 1
2 0 午饭 24 0
2 3 超市 58.2 1
3 0 早餐 8 0
3 6 话费充值 50 1
4 0 晚饭 36 0
5 1 打车 19.8 1
5 0 咖啡 18 0
7 0 朋友聚餐 142 2
7 5 电影 45 0
8 0 午饭 26 0
9 1 地铁 4 1
9 0 午饭 25 0
10 10 11月工资 12000 3
11 2 羊毛衫 389 2
11 2 机械键盘 429 2
11 3 纸巾 39.9 1
12 0 外卖 31 0
13 1 打车 28 1
14 0 火锅 158 2
15 3 牙膏 26.9 1
16 0 午饭 24 0
17 0 咖啡 19 0
17 1 地铁 4 1
19 7 牙科检查 120 1
20 0 晚饭 44 0
21 0 早午餐 52 0
21 5 桌游 60 0
23 0 午饭 27 0
24 1 地铁 4 1
24 9 网课 99 1
25 0 早餐 9 0
26 0 晚饭 48 0
27 1 打车 32 1
28 0 朋友聚餐 176 2
28 2 围巾 129 2
29 3 超市 73.4 1
30 0 午饭 26 0''',
  '''
1 0 早餐 8.5 0
1 1 地铁 4 1
1 4 房租 2800 3
2 0 午饭 26 0
2 3 超市 64.3 1
3 0 晚饭 38 0
3 6 话费充值 50 1
4 1 打车 23.6 1
4 0 咖啡 18 0
5 2 冬季外套 459 2
6 5 电影两张 76 0
6 0 朋友聚餐 168 2
7 0 早餐 9 0
8 1 地铁 4 1
8 0 午饭 24 0
9 9 技术书 89 1
10 10 12月工资 12000 3
10 0 午饭 27 0
11 7 感冒药 36.8 1
12 2 耳机 299 2
12 0 外卖 32 0
13 5 游戏 68 1
14 0 火锅 186 2
14 1 打车 31 1
15 3 洗衣液、纸巾 45.9 1
16 0 午饭 25 0
16 1 地铁 4 1
17 8 同事生日礼物 120 0
17 0 晚饭 42 0
18 0 咖啡 22 0
18 1 地铁 4 1
19 2 书架 159 1
19 0 午饭 28 0
20 12 收到红包 200 0
20 0 早午餐 48 0
21 1 地铁 4 1
21 0 午饭 26 0
22 0 咖啡 19 0
22 3 超市 72.5 1
23 0 午饭 29 0
23 1 打车 27.4 1
24 0 平安夜晚饭 238 2
24 0 苹果 15.8 0
25 0 早餐 9 0
25 1 地铁 4 1''',
];

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final options = previewQuery(args);
  final run = options['run'];
  if (run == null || !RegExp(r'^[a-z0-9-]{8,60}$').hasMatch(run)) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('请提供独立合成运行标识。'))),
      ),
    );
    return;
  }
  final database = AppDatabase(await openPreviewDatabase(run));
  // who=in: signed in to a made-up server; who=out: the sign-in page.
  // people=on (with who=in): five books kept with made-up people.
  final who = options['who'];
  final world = who == 'in' && options['people'] == 'on'
      ? MadeUpWorld(
          database,
          DataSpace(
            server: ServerAddress.parse('https://flowtrace.example.test'),
            serverInstanceId: PreviewServer.instance,
            userId: MadeUp.me,
          ),
        )
      : null;
  final AppController app;
  if (who == 'in' || who == 'out') {
    final address = ServerAddress.parse('https://flowtrace.example.test');
    final server = PreviewServer(
      userId: _id(1),
      epoch: _id(3),
      bookId: _id(10),
      web: kIsWeb,
      books: world == null
          ? null
          : [
              (MadeUp.home, '日常', 'CNY', false),
              (MadeUp.deco, '装修', 'CNY', true),
              (MadeUp.flat, '合租', 'CNY', true),
              (MadeUp.trip, '国庆旅行', 'CNY', true),
              (MadeUp.kyoto, '京都旅行', 'JPY', false),
            ],
    );
    final identity = IdentityController(
      repository: LocalRepository(database),
      api: ApiClient(server.client),
      vault: PreviewVault(),
      csrfReader: () => 'synthetic-preview-csrf',
    );
    app = AppController(
      database,
      identity: identity,
      peopleSource: world == null
          ? null
          : MadeUpPeople(world, pause: const Duration(milliseconds: 1600)),
    );
    await app.setServerAddress(address.toString());
    await identity.configure(address);
    if (who == 'in') {
      await identity.signIn(
        username: 'xiaoman',
        password: 'preview-only-password',
      );
      while (app.switchingSpace || app.space?.id != identity.accountSpace?.id) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    app.loading = false;
  } else {
    app = AppController(database)
      ..space = DataSpace(
        server: ServerAddress.parse('http://127.0.0.1:18207'),
        serverInstanceId: 'synthetic-ui-preview',
        userId: _id(1),
      )
      ..loading = false;
  }
  final space = app.space!;
  if (space.verified) {
    await app.repository.registerSpace(space);
    if (await SyncStore(app.repository).state(space) == null) {
      await SyncStore(
        app.repository,
      ).configure(space, app.identity?.clientId ?? _id(2), _id(3));
    }
  }
  await app.preferences.initialize();
  await app.preferences.update(
    app.preferences.value.copyWith(
      themeMode: options['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light,
      hideAmounts: options['hide'] == 'on',
    ),
  );
  await app.labs.setGlass(options['glass'] != 'off');
  await app.labs.setSteady(options['steady'] != 'off');
  await app.protection.initialize();
  if (world != null && (await app.ledger.read(space)).books.isEmpty) {
    await world.seed();
  }
  if (space.verified && (await app.ledger.read(space)).books.isEmpty) {
    final now = DateTime.now();
    String day(int n) =>
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${n.toString().padLeft(2, '0')}';
    Map<String, Object> money(String minor) => {
      'currency': 'CNY',
      'currency_scale': 2,
      'amount_minor': minor,
    };
    await app.ledger.save(
      space,
      entityType: 'book',
      entityId: _id(10),
      scopeId: space.userId,
      payload: {
        'name': '日常生活',
        'currency': 'CNY',
        'timezone': 'Asia/Shanghai',
        'month_start_day': 1,
        'show_assets': true,
      },
    );
    for (final (i, row) in _categories.indexed) {
      final [name, ...subs] = row.split(' ');
      final income = i >= 10;
      await app.ledger.save(
        space,
        entityType: 'category',
        entityId: _id(11 + i),
        scopeId: _id(10),
        payload: {
          'name': name,
          'kind': income ? 'income' : 'expense',
          'parent_id': null,
          'icon': 'book',
          'sort_order': i,
        },
      );
      for (final (j, sub) in subs.indexed) {
        await app.ledger.save(
          space,
          entityType: 'category',
          entityId: _id(1000 + i * 10 + j),
          scopeId: _id(10),
          payload: {
            'name': sub,
            'kind': income ? 'income' : 'expense',
            'parent_id': _id(11 + i),
            'icon': 'book',
            'sort_order': j,
          },
        );
      }
    }
    for (final (i, item) in [
      ('微信零钱', 'cash', '400000'),
      ('支付宝', 'cash', '600000'),
      ('招行信用卡', 'credit_card', '0'),
      ('招行储蓄卡', 'cash', '2000000'),
      ('现金', 'cash', '32000'),
    ].indexed) {
      await app.ledger.save(
        space,
        entityType: 'account',
        entityId: _id(40 + i),
        scopeId: space.userId,
        payload: {
          'name': item.$1,
          'kind': item.$2,
          'opening': money(item.$3),
          'opening_date':
              '${DateTime(now.year, now.month - 2).year}-${DateTime(now.year, now.month - 2).month.toString().padLeft(2, '0')}-01',
          'include_in_net_assets': true,
          'hidden': false,
        },
      );
    }
    for (final (i, tag) in ['网购', '家用', '旅行', '聚会', '礼物', '换季'].indexed) {
      await app.ledger.save(
        space,
        entityType: 'tag',
        entityId: _id(60 + i),
        scopeId: _id(10),
        payload: {
          'name': tag,
          'color': '#2279D7',
          'kind': 'tag',
          'group_id': null,
          'archived': false,
          'sort_order': i,
        },
      );
    }
    // 另外三本，书架上才看得出厚薄。
    for (final (b, (name, count, currency)) in [
      ('装修', 61, 'CNY'),
      ('京都旅行', 38, 'JPY'),
      ('爸妈家', 19, 'CNY'),
    ].indexed) {
      await app.ledger.save(
        space,
        entityType: 'book',
        entityId: _id(130 + b),
        scopeId: space.userId,
        payload: {
          'name': name,
          'currency': currency,
          'timezone': 'Asia/Shanghai',
          'month_start_day': 1,
          'show_assets': true,
        },
      );
      for (var i = 0; i < count; i++) {
        final on = now.subtract(Duration(days: 1 + i * 2 + b));
        await app.ledger.save(
          space,
          entityType: 'bill',
          entityId: _id(3000 + b * 200 + i),
          scopeId: _id(130 + b),
          payload: {
            'book_id': _id(130 + b),
            'bill_type': 'expense',
            'money': {
              'currency': currency,
              'currency_scale': currency == 'JPY' ? 0 : 2,
              'amount_minor': '${1200 + (i * 7919) % 90000}',
            },
            'business_date': on.toIso8601String().substring(0, 10),
            'business_timezone': 'Asia/Shanghai',
            'note': name,
          },
        );
      }
    }
    // 前两个月和这个月（只到今天），和已经确认的示例是同一份虚构账单。
    var serial = 200;
    for (final (ago, month) in _months.indexed) {
      final first = DateTime(now.year, now.month - 2 + ago);
      final days = DateTime(first.year, first.month + 1, 0).day;
      for (final row in month.trim().split('\n')) {
        final [on, category, note, yuan, account] = row.trim().split(' ');
        final n = int.parse(on);
        if (n > days || ago == 2 && n > now.day) continue;
        final root = int.parse(category);
        await app.ledger.save(
          space,
          entityType: 'bill',
          entityId: _id(serial++),
          scopeId: _id(10),
          payload: {
            'book_id': _id(10),
            'bill_type': root >= 10 ? 'income' : 'expense',
            'category_id': _id(11 + root),
            'account_id': _id(40 + int.parse(account)),
            'money': money('${(double.parse(yuan) * 100).round()}'),
            'business_date':
                '${first.year}-${first.month.toString().padLeft(2, '0')}-${on.padLeft(2, '0')}',
            'business_timezone': 'Asia/Shanghai',
            'note': note,
          },
        );
      }
    }
    await app.ledger.save(
      space,
      entityType: 'budget',
      entityId: _id(121),
      scopeId: _id(130),
      payload: {
        'period_start': day(1),
        'period_end_exclusive':
            '${DateTime(now.year, now.month + 1).year}-${DateTime(now.year, now.month + 1).month.toString().padLeft(2, '0')}-01',
        'total': money('900000'),
        'categories': const [],
        'carry_forward': false,
      },
    );
    await app.ledger.save(
      space,
      entityType: 'budget',
      entityId: _id(120),
      scopeId: _id(10),
      payload: {
        'period_start': day(1),
        'period_end_exclusive':
            '${DateTime(now.year, now.month + 1).year}-${DateTime(now.year, now.month + 1).month.toString().padLeft(2, '0')}-01',
        'total': money('600000'),
        'categories': [
          for (final (category, limit) in const [
            (4, '280000'),
            (0, '120000'),
            (2, '90000'),
            (1, '20000'),
            (5, '20000'),
          ])
            {'category_id': _id(11 + category), 'limit': money(limit)},
        ],
        'carry_forward': false,
      },
    );
    await app.repository.writeSetting(
      'ledger.selected-book.${space.id}',
      _id(10),
    );
  }
  runApp(FlowTraceApp(controller: app));
  final steps = options['steps'];
  if (steps != null) {
    await Future<void>.delayed(const Duration(seconds: 2));
    await playSteps(steps, (text) => previewReport(options, text));
  }
}
