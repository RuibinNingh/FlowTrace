import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 守门测试：页面代码只能从 `lib/ui/` 取样式。
///
/// 规则见 `lib/ui/README.md` §五。旧页面里还没迁移的写法记录在 [_legacy]
/// 里，数量只能减少不能增加（棘轮）。迁移完一个文件后把它从表里删掉。
const _patterns = {
  'Color(0x': r'Color\(0x',
  'Colors.*': r'(?<![A-Za-z])Colors\.(?!transparent)\w+',
  'fontSize: <number>': r'fontSize:\s*\d',
  'BoxShadow': r'BoxShadow\(',
  'LinearGradient': r'LinearGradient\(',
};

/// 文件 → 允许的旧写法总数（2026-12-20 迁移起点）。
const _legacy = <String, int>{
  'lib/features/calendar/calendar_view.dart': 3,
  'lib/features/data_tools/stage_import_panel.dart': 1,
  'lib/features/drafts/drafts_page.dart': 2,
  'lib/features/identity/account_page.dart': 2,
  'lib/features/management/management_editor.dart': 1,
  'lib/features/management/management_page.dart': 1,
  'lib/features/protection/protection_gate.dart': 1,
};

int _count(String text) {
  var total = 0;
  for (final pattern in _patterns.values) {
    total += RegExp(pattern).allMatches(text).length;
  }
  return total;
}

void main() {
  test(
    'feature code does not add hard-coded colors, font sizes or shadows',
    () {
      final root = Directory('lib/features');
      final violations = <String>[];
      for (final file in root.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart')) continue;
        final path = file.path.replaceAll(r'\', '/');
        final text = file.readAsStringSync();
        final count = _count(text);
        final allowed = _legacy[path] ?? 0;
        if (count > allowed) {
          final details = [
            for (final entry in _patterns.entries)
              if (RegExp(entry.value).hasMatch(text))
                '${entry.key}×${RegExp(entry.value).allMatches(text).length}',
          ].join(', ');
          violations.add('$path: $count > $allowed ($details)');
        }
      }
      expect(
        violations,
        isEmpty,
        reason:
            '请改用 context.ft / FlowText / lib/ui 组件（见 lib/ui/README.md）。'
            '确需新令牌时先加到 lib/ui/flow_tokens.dart。',
      );
    },
  );

  test('legacy allowances only shrink', () {
    for (final entry in _legacy.entries) {
      final file = File(entry.key);
      if (!file.existsSync()) continue;
      expect(
        _count(file.readAsStringSync()),
        lessThanOrEqualTo(entry.value),
        reason: '${entry.key} 的旧写法数量增加了',
      );
    }
  });

  test('ui kit is exported from one barrel and documented', () {
    final barrel = File('lib/ui/ui.dart').readAsStringSync();
    final readme = File('lib/ui/README.md').readAsStringSync();
    for (final file in Directory('lib/ui').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (!name.startsWith('ft_') || !name.endsWith('.dart')) continue;
      expect(
        barrel,
        contains("export '$name';"),
        reason: '$name 未从 ui.dart 导出',
      );
      final classes = RegExp(
        r'^(?:final )?class (Ft\w+)',
        multiLine: true,
      ).allMatches(file.readAsStringSync()).map((m) => m.group(1)!);
      for (final name in classes) {
        if (const {'FtBar', 'FtKeyValue'}.contains(name)) continue;
        expect(readme, contains(name), reason: '$name 没有写进 lib/ui/README.md');
      }
    }
  });
}
