import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 守门测试：页面代码只能从 `lib/ui/` 取样式。
///
/// 规则见 `lib/ui/README.md` §五。所有页面都遵守同一规则。
const _patterns = {
  'Color(0x': r'Color\(0x',
  'Colors.*': r'(?<![A-Za-z])Colors\.(?!transparent)\w+',
  'fontSize: <number>': r'fontSize:\s*\d',
  'BoxShadow': r'BoxShadow\(',
  'LinearGradient': r'LinearGradient\(',
  // Glass and menus have shared components; see README §四 4.8.
  'BackdropFilter': r'BackdropFilter\(',
  'FragmentProgram': r'Fragment(Program|Shader)',
  'PopupMenuButton': r'PopupMenuButton[<(]',
  'showMenu': r'(?<!\w)showMenu[<(]',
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
        const allowed = 0;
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

  test('style guard catches all forbidden families', () {
    expect(
      _count(
        'Color(0xFFFFFFFF) Colors.black fontSize: 16 BoxShadow( LinearGradient( '
        'BackdropFilter( FragmentProgram PopupMenuButton<String>( showMenu<int>(',
      ),
      9,
    );
    expect(_count('FlowText.body.copyWith(color: context.ft.ink)'), 0);
    expect(_count('showFtMenu<int>( FtMenuButton<String>('), 0);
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
