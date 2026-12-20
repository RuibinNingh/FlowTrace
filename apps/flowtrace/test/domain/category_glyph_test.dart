import 'package:flowtrace/domain/ledger/category_glyph.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('字标按可见字素和 UTF-16 长度验证', () {
    for (final value in ['餐', '👩‍💻', 'e\u0301', '🇨🇳']) {
      expect(validCategoryGlyph(value), isTrue, reason: value);
    }
    for (final value in [
      '',
      ' ',
      'AB',
      '工资',
      '👨‍👩‍👧‍👦',
      '\u200b',
      '\u0301',
      '\n',
    ]) {
      expect(validCategoryGlyph(value), isFalse, reason: value);
    }
  });
}
