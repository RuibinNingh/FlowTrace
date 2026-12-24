import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../local/local_repository.dart';

/// 实验室开关。单独保存，退回不认识它们的旧版时，其他显示设置不受影响。
class LabsController extends ChangeNotifier {
  LabsController(this.repository);
  final LocalRepository repository;
  static const settingKey = 'app.labs.v1';

  bool _glass = false, _disposed = false;

  /// 测试版液态玻璃。读不出来时按关闭处理。
  bool get glass => _glass;

  Future<void> initialize() async {
    var value = false;
    try {
      final raw = await repository.readSetting(settingKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      value = decoded is Map && decoded['glass'] == true;
    } catch (_) {
      // A trial feature must never keep the app from starting.
    }
    _set(value);
  }

  Future<void> setGlass(bool value) async {
    await repository.writeSetting(settingKey, jsonEncode({'glass': value}));
    _set(value);
  }

  void _set(bool value) {
    if (_disposed || value == _glass) return;
    _glass = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
