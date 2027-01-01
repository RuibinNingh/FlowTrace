import 'dart:typed_data';

import 'report_saver_unsupported.dart'
    if (dart.library.io) 'report_saver_native.dart'
    if (dart.library.js_interop) 'report_saver_web.dart'
    as platform;

enum ReportSaved { saved, downloading, cancelled }

/// Hands the finished text to the system's own save dialog or download.
Future<ReportSaved> saveReport(String name, Uint8List bytes) =>
    platform.saveReport(name, bytes);
