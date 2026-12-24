// Synthetic UI acceptance entry point. Never connects to an API or opens the
// normal application database. Production builds continue to use lib/main.dart.
import 'package:flutter/material.dart';

import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/sync/sync_store.dart';

import 'preview_host_native.dart'
    if (dart.library.js_interop) 'preview_host_web.dart';
import 'preview_steps.dart';

String _id(int n) => '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';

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
  final app = AppController(AppDatabase(await openPreviewDatabase(run)))
    ..space = DataSpace(
      server: ServerAddress.parse('http://127.0.0.1:18207'),
      serverInstanceId: 'synthetic-ui-preview',
      userId: _id(1),
    )
    ..loading = false;
  final space = app.space!;
  await app.repository.registerSpace(space);
  await SyncStore(app.repository).configure(space, _id(2), _id(3));
  await app.preferences.initialize();
  await app.preferences.update(
    app.preferences.value.copyWith(
      themeMode: options['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light,
      groupThousands: true,
    ),
  );
  await app.labs.setGlass(options['glass'] == 'on');
  await app.protection.initialize();
  final existing = await app.ledger.read(space);
  if (existing.books.isEmpty) {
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
      },
    );
    for (final item in [
      (11, '餐饮', 'food', 'expense'),
      (12, '交通', 'transport', 'expense'),
      (13, '购物', 'shopping', 'expense'),
      (14, '日用', 'home', 'expense'),
      (15, '居住', 'home', 'expense'),
      (16, '娱乐', 'book', 'expense'),
      (17, '通讯', 'book', 'expense'),
      (18, '医疗', 'health', 'expense'),
      (19, '人情', 'book', 'expense'),
      (20, '学习', 'book', 'expense'),
      (21, '工资', 'book', 'income'),
      (22, '红包', 'book', 'income'),
    ]) {
      await app.ledger.save(
        space,
        entityType: 'category',
        entityId: _id(item.$1),
        scopeId: _id(10),
        payload: {
          'name': item.$2,
          'kind': item.$4,
          'parent_id': null,
          'icon': item.$3,
          'sort_order': item.$1,
        },
      );
    }
    // Synthetic month mirroring the paper-ledger prototype (only past days).
    var serial = 200;
    for (final item in [
      (1, 11, '850', '早餐'),
      (1, 12, '400', '地铁'),
      (1, 15, '280000', '本月房租'),
      (2, 11, '2600', '午饭'),
      (2, 14, '6430', '超市'),
      (3, 11, '3800', '晚饭'),
      (3, 17, '5000', '话费充值'),
      (4, 12, '2360', '打车'),
      (4, 11, '1800', '咖啡'),
      (5, 13, '45900', '冬季外套'),
      (6, 16, '7600', '电影 · 两张'),
      (6, 11, '16800', '朋友聚餐'),
      (7, 11, '900', '早餐'),
      (8, 12, '400', '地铁'),
      (8, 11, '2400', '午饭'),
      (9, 20, '8900', '技术书'),
      (10, 11, '2700', '午饭'),
      (11, 18, '3680', '感冒药'),
      (12, 13, '29900', '耳机'),
      (12, 11, '3200', '外卖'),
      (13, 16, '6800', '游戏'),
      (14, 11, '18600', '火锅'),
      (14, 12, '3100', '打车'),
      (15, 14, '4590', '洗衣液、纸巾'),
      (16, 11, '2500', '午饭'),
      (16, 12, '400', '地铁'),
      (17, 19, '12000', '同事生日礼物'),
      (17, 11, '4200', '晚饭'),
      (18, 11, '2200', '咖啡'),
      (18, 12, '400', '地铁'),
      (19, 13, '15900', '书架'),
      (19, 11, '2800', '午饭'),
      (20, 11, '4800', '早午餐'),
    ]) {
      if (item.$1 > now.day) continue;
      await app.ledger.save(
        space,
        entityType: 'bill',
        entityId: _id(serial++),
        scopeId: _id(10),
        payload: {
          'book_id': _id(10),
          'bill_type': 'expense',
          'category_id': _id(item.$2),
          'money': money(item.$3),
          'business_date': day(item.$1),
          'business_timezone': 'Asia/Shanghai',
          'note': item.$4,
        },
      );
    }
    for (final item in [
      (10, 21, '1200000', '本月工资'),
      (20, 22, '20000', '收到红包'),
    ]) {
      if (item.$1 > now.day) continue;
      await app.ledger.save(
        space,
        entityType: 'bill',
        entityId: _id(serial++),
        scopeId: _id(10),
        payload: {
          'book_id': _id(10),
          'bill_type': 'income',
          'category_id': _id(item.$2),
          'money': money(item.$3),
          'business_date': day(item.$1),
          'business_timezone': 'Asia/Shanghai',
          'note': item.$4,
        },
      );
    }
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
        'categories': [],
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
