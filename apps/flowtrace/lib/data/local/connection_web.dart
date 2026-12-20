import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:web/web.dart' as web;

Future<QueryExecutor> openConnection() async {
  // A release activates all tabs together. Drift probes OPFS by opening
  // the same exclusive test file in each worker. Concurrent probes can
  // disagree and start a second, empty database in IndexedDB.
  final navigator = web.window.navigator;
  if (!navigator.has('locks')) return _openDatabase();
  late QueryExecutor opened;
  await navigator.locks
      .request(
        'flowtrace.database.open.v1',
        ((web.Lock lock) {
          return _openDatabase().then<JSAny?>((db) {
            opened = db;
            return null;
          }).toJS;
        }).toJS,
      )
      .toDart;
  return opened;
}

Future<QueryExecutor> _openDatabase() async {
  final opened = await WasmDatabase.open(
    databaseName: 'flowtrace',
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
  );
  if (opened.chosenImplementation == WasmStorageImplementation.inMemory ||
      opened.chosenImplementation ==
          WasmStorageImplementation.unsafeIndexedDb) {
    await opened.resolvedExecutor.close();
    throw UnsupportedError('浏览器未提供安全的多标签页持久化存储，不能将草稿标为已保存。');
  }
  return opened.resolvedExecutor;
}
