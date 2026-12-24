import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// Memory only: a native preview never opens or creates a database file.
Future<QueryExecutor> openPreviewDatabase(String run) async =>
    NativeDatabase.memory();

/// Windows passes `--preview=<query>`; Android is built with `PREVIEW_QUERY`.
Map<String, String> previewQuery(List<String> args) {
  const built = String.fromEnvironment('PREVIEW_QUERY');
  final given = args.where((a) => a.startsWith('--preview=')).firstOrNull;
  return Uri(
    query: given?.substring('--preview='.length) ?? built,
  ).queryParameters;
}

void previewReport(Map<String, String> query, String text) {
  final path = query['report'];
  if (path == null) {
    // ignore: avoid_print
    print(text);
  } else {
    File(path).writeAsStringSync('$text\n', mode: FileMode.append);
  }
}
