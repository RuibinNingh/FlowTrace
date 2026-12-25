import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/domain/search/note_text.dart';

void main() {
  test('a list row shows one line of a longer note', () {
    expect(noteLine('午饭'), '午饭');
    expect(noteLine('  \n\n和客户吃饭\r\n发票已开\n'), '和客户吃饭 …');
    expect(noteLine('\n午饭\n\n'), '午饭');
    expect(noteLine(' \n '), '');
    expect(noteLine('和客户吃饭\n发票已开', words: ['发票']), '发票已开 …');
    expect(noteLine('和客户吃饭\n发票已开', words: ['没有']), '和客户吃饭 …');
  });

  test('line breaks are unified and blank lines kept', () {
    expect(normalizeNote('一\r\n\r\n二\r三\n'), '一\n\n二\n三\n');
  });

  test('the first line stands for the note without a mark', () {
    expect(firstNoteLine('  \n\n和客户吃饭\r\n发票已开\n'), '和客户吃饭');
    expect(firstNoteLine(' \n '), '');
  });
}
