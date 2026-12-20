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
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/features/data_tools/data_tools_page.dart';

String _id(int n) => '88888888-8888-4888-8888-${n.toString().padLeft(12, '0')}';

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
        loadCatalog: (_) async => DataToolsCatalog(
          books: [
            DataToolsBookOption(
              id: _id(10),
              name: '导入验收账本（合成）',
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
