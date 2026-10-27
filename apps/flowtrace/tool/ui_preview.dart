// Synthetic UI acceptance entry point. Never connects to an API or opens the
// normal application database. Production builds continue to use lib/main.dart.
import 'package:drift/wasm.dart';
import 'package:flutter/material.dart';

import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/sync/sync_store.dart';

String _id(int n) => '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final run = Uri.base.queryParameters['run'];
  if (run == null || !RegExp(r'^[a-z0-9-]{8,60}$').hasMatch(run)) {
    runApp(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('请提供独立合成运行标识。'))),
      ),
    );
    return;
  }
  final opened = await WasmDatabase.open(
    databaseName: 'flowtrace-ui-preview-$run',
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
  );
  final app = AppController(AppDatabase(opened.resolvedExecutor))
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
      themeMode: Uri.base.queryParameters['theme'] == 'dark'
          ? ThemeMode.dark
          : ThemeMode.light,
      groupThousands: true,
    ),
  );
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
        'name': '日常生活 · 合成演示',
        'currency': 'CNY',
        'timezone': 'Asia/Shanghai',
        'month_start_day': 1,
      },
    );
    for (final item in [
      (11, '餐饮', 'food'),
      (12, '交通', 'transport'),
      (13, '购物', 'shopping'),
    ]) {
      await app.ledger.save(
        space,
        entityType: 'category',
        entityId: _id(item.$1),
        scopeId: _id(10),
        payload: {
          'name': item.$2,
          'kind': 'expense',
          'parent_id': null,
          'icon': item.$3,
          'sort_order': item.$1,
        },
      );
    }
    for (final item in [
      (101, 2, 11, '3600', '早餐与咖啡'),
      (102, 5, 12, '2800', '周末出行'),
      (103, 8, 13, '26900', '生活用品'),
      (104, 13, 11, '6800', '朋友聚餐'),
      (105, 18, 12, '4500', '通勤交通'),
      (106, 22, 11, '3200', '午餐'),
      (107, 25, 13, '18900', '日用补给'),
      (108, 27, 11, '4800', '晚餐'),
    ]) {
      await app.ledger.save(
        space,
        entityType: 'bill',
        entityId: _id(item.$1),
        scopeId: _id(10),
        payload: {
          'book_id': _id(10),
          'bill_type': 'expense',
          'category_id': _id(item.$3),
          'money': money(item.$4),
          'business_date': day(item.$2),
          'business_timezone': 'Asia/Shanghai',
          'note': item.$5,
        },
      );
    }
    await app.ledger.save(
      space,
      entityType: 'bill',
      entityId: _id(110),
      scopeId: _id(10),
      payload: {
        'book_id': _id(10),
        'bill_type': 'income',
        'money': money('1200000'),
        'business_date': day(10),
        'business_timezone': 'Asia/Shanghai',
        'note': '合成收入',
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
        'total': money('300000'),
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
}
