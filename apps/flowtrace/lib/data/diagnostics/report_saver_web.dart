import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'report_saver.dart';

Future<ReportSaved> saveReport(String name, Uint8List bytes) async {
  final file = XFile.fromData(
    bytes,
    name: name,
    mimeType: 'text/plain;charset=utf-8',
  );
  await file.saveTo(name);
  return ReportSaved.downloading;
}
