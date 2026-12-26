// Synthetic browser acceptance only. Production remains lib/main.dart.
import 'dart:convert';

import 'package:drift/wasm.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;

import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/data_tools/data_tools_repository.dart';
import 'package:flowtrace/data/data_tools/stage_import_lease.dart';
import 'package:flowtrace/data/data_tools/stage_import_store.dart';
import 'package:flowtrace/data/data_tools/data_tools_models.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/ledger/ledger_repository.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/preferences/app_preferences.dart';
import 'package:flowtrace/features/data_tools/data_tools_page.dart';

String _id(int n) => '88888888-8888-4888-8888-${n.toString().padLeft(12, '0')}';

/// About three months of made-up bills in the only book.
Future<void> _seed(LedgerRepository ledger, DataSpace space) async {
  await ledger.save(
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
  final now = DateTime.now();
  for (var i = 0; i < 90; i++) {
    final on = now.subtract(Duration(days: i));
    if (i % 7 == 3) continue;
    await ledger.save(
      space,
      entityType: 'bill',
      entityId: _id(1000 + i),
      scopeId: _id(10),
      payload: {
        'book_id': _id(10),
        'bill_type': 'expense',
        'money': {
          'currency': 'CNY',
          'currency_scale': 2,
          'amount_minor': '${900 + (i * 7919) % 26000}',
        },
        'business_date': on.toIso8601String().substring(0, 10),
        'business_timezone': 'Asia/Shanghai',
        'note': const ['午饭', '地铁', '超市', '咖啡'][i % 4],
      },
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final run = Uri.base.queryParameters['run'];
  if (run == null || !RegExp(r'^[a-z0-9-]{8,60}$').hasMatch(run)) return;
  WidgetsBinding.instance.ensureSemantics();
  final opened = await WasmDatabase.open(
    databaseName: 'flowtrace-import-preview-$run',
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
  );
  final database = AppDatabase(opened.resolvedExecutor);
  final local = LocalRepository(database);
  final space = DataSpace(
    server: ServerAddress.parse('http://127.0.0.1:18208'),
    serverInstanceId: 'synthetic-import-preview',
    userId: _id(1),
  );
  await local.registerSpace(space);
  final ledger = LedgerRepository(local);
  await _seed(ledger, space);
  final saved = await ledger.read(
    space,
    query: const LedgerQuery(includeArchived: true),
  );
  // The export counts only what the server has; pretend all of it has arrived.
  LedgerEntity there(LedgerEntity e) => LedgerEntity(
    id: e.id,
    type: e.type,
    scopeId: e.scopeId,
    revision: e.revision,
    payload: e.payload,
    projection: e.projection,
    pending: false,
    conflicted: false,
    deleted: false,
    canEdit: e.canEdit,
    effectiveArchived: false,
  );
  final bills = [for (final bill in saved.bills) there(bill)];
  final view = LedgerView(
    epoch: saved.epoch,
    syncStatus: saved.syncStatus,
    pendingCount: 0,
    writable: true,
    entities: [...saved.books, ...bills],
    books: saved.books,
    categories: const [],
    tags: const [],
    accounts: const [],
    bills: bills,
    balances: const {},
    scopeRoles: saved.scopeRoles,
  );
  final hide = Uri.base.queryParameters['hide'] == 'on';
  final authority = ChangeNotifier();
  Future<Map<String, Object?>> previewRequest(
    String method,
    String path, {
    String? bodyJson,
    List<int>? bytes,
    Map<String, String>? headers,
  }) async {
    final response = http.Request(
      method,
      Uri.base.resolve('/preview-stage$path'),
    )..headers.addAll(headers ?? {'Content-Type': 'application/json'});
    if (bytes != null) {
      response.bodyBytes = bytes;
    } else if (bodyJson != null) {
      response.body = bodyJson;
    }
    final result = await http.Response.fromStream(await response.send());
    if (result.statusCode >= 400) {
      throw ApiFailure('preview_only', '隔离预览请求未完成', status: result.statusCode);
    }
    return dataToolsObject(jsonDecode(result.body));
  }

  final data = DataToolsLease(
    space: space,
    clientId: _id(2),
    epoch: _id(3),
    supportsGroupPull: true,
    isCurrent: () => true,
    request: (method, path, {body, bodyJson, bodyBytes, contentType}) async {
      if (path.contains('/history')) {
        return {
          'batches': <Object?>[],
          'limit': 100,
          'has_more': false,
          'next_cursor': null,
        };
      }
      if (path.endsWith('/parse') && bodyBytes != null) {
        final response = await http.post(
          Uri.base.resolve('/preview-parse'),
          headers: {'Content-Type': contentType!},
          body: bodyBytes,
        );
        return (jsonDecode(response.body) as Map).cast<String, Object?>();
      }
      if (path.contains('/import-stages')) {
        return previewRequest(method, path, bodyJson: bodyJson);
      }
      throw const ApiFailure('preview_only', '此隔离页面只验证解析和本机原件保存。');
    },
    download: (path, {method = 'GET', body, maxBytes = 1024}) async =>
        throw const ApiFailure('preview_only', '未启用下载。'),
  );
  final stage = StageImportLease(
    data: data,
    sessionId: _id(4),
    supportsStages: true,
    upload: (path, bytes, chunkSha256) => previewRequest(
      'PUT',
      path,
      bytes: bytes,
      headers: {
        'Content-Type': 'application/octet-stream',
        'X-Chunk-SHA256': chunkSha256,
      },
    ),
  );
  runApp(
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: Uri.base.queryParameters['theme'] == 'dark'
          ? ThemeMode.dark
          : ThemeMode.light,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: DataToolsPage(
        repository: DataToolsRepository(local),
        captureLease: () => data,
        ledger: view,
        hideAmounts: hide,
        preferences: AppPreferences(hideAmounts: hide),
        initialTab: Uri.base.queryParameters['tab'] == 'export' ? 1 : 0,
        loadCatalog: (_) async => DataToolsCatalog(
          books: [
            DataToolsBookOption(
              id: _id(10),
              name: '日常生活',
              currency: 'CNY',
              currencyScale: 2,
              timezone: 'Asia/Shanghai',
            ),
          ],
          resources: [
            for (var n = 0; n < 2; n++)
              DataToolsResourceOption(
                id: _id(20 + n),
                kind: 'category',
                name: n == 0 ? '日常消费' : '其他收入',
                scopeId: _id(10),
                categoryKind: n == 0 ? 'expense' : 'income',
              ),
          ],
        ),
        onMutation: (_, result, {required undo}) async =>
            throw StateError('No financial writes in acceptance'),
        authority: authority,
        authorityKey: () => run,
        stageStore: StageImportStore(local),
        captureStageLease: () => stage,
        refreshStageProjection: (_) async {},
        // Synthetic acceptance only: pretends the new categories were
        // accepted so the 「将新建」 path can be clicked through in a browser.
        createResources: (_, _) async {},
      ),
    ),
  );
}
