import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

import 'report_saver.dart';

const _android = MethodChannel('flowtrace/image_export');

Future<ReportSaved> saveReport(String name, Uint8List bytes) async {
  if (Platform.isAndroid) {
    final token = await _android.invokeMethod<String>('choose', {
      'reportName': name,
    });
    if (token == null) return ReportSaved.cancelled;
    try {
      await _android.invokeMethod<void>('stage', {
        'token': token,
        'bytes': bytes,
      });
      await _android.invokeMethod<void>('commit', {'token': token});
    } catch (_) {
      await _android.invokeMethod<void>('discard', {'token': token});
      rethrow;
    }
    return ReportSaved.saved;
  }
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [
      XTypeGroup(label: '文本文件', extensions: ['txt']),
    ],
  );
  if (location == null) return ReportSaved.cancelled;
  await File(location.path).writeAsBytes(bytes, flush: true);
  return ReportSaved.saved;
}
