import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../local/local_repository.dart';

/// 液态玻璃的两个开关。单独保存，退回不认识它的旧版时，其他显示设置不受影响。
/// 名字沿用它还在“实验室”里的时候，已经保存的选择才接得上。
class LabsController extends ChangeNotifier {
  LabsController(this.repository);
  final LocalRepository repository;
  static const settingKey = 'app.labs.v1';

  bool _glass = false, _steady = true, _disposed = false;

  /// 没选过就打开；自己关掉的保持关闭；读不出来时按关闭处理。
  bool get glass => _glass;

  /// 水滴滑过时按钮不变形。没选过就打开，以前只存过玻璃开关的也算没选过。
  bool get steady => _steady;

  Future<void> initialize() async {
    var glass = false, steady = true;
    try {
      final raw = await repository.readSetting(settingKey);
      if (raw == null) {
        glass = true;
      } else {
        final decoded = jsonDecode(raw);
        glass = decoded is Map && decoded['glass'] == true;
        steady = decoded is! Map || decoded['steady'] != false;
      }
    } catch (_) {
      // How things look must never keep the app from starting.
    }
    _set(glass, steady);
  }

  Future<void> setGlass(bool value) => _save(value, _steady);
  Future<void> setSteady(bool value) => _save(_glass, value);

  Future<void> _save(bool glass, bool steady) async {
    await repository.writeSetting(
      settingKey,
      jsonEncode({'glass': glass, 'steady': steady}),
    );
    _set(glass, steady);
  }

  void _set(bool glass, bool steady) {
    if (_disposed || glass == _glass && steady == _steady) return;
    _glass = glass;
    _steady = steady;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
