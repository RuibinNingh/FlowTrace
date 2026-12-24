import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';

Future<QueryExecutor> openPreviewDatabase(String run) async {
  final opened = await WasmDatabase.open(
    databaseName: 'flowtrace-ui-preview-$run',
    sqlite3Uri: Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
  );
  return opened.resolvedExecutor;
}

Map<String, String> previewQuery(List<String> args) => Uri.base.queryParameters;

// Read by the browser script that drives the preview.
// ignore: avoid_print
void previewReport(Map<String, String> query, String text) => print(text);
