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

  test('a hash word ends at the cursor and is not part of a longer word', () {
    expect(hashWordAt('午饭 #出', 5), (start: 3, end: 5, word: '出'));
    expect(hashWordAt('＃', 1), (start: 0, end: 1, word: ''));
    expect(hashWordAt('发票#待报销', 6), (start: 2, end: 6, word: '待报销'));
    expect(hashWordAt('#出差 午饭', 6), isNull);
    expect(hashWordAt('学 C#', 4), isNull);
    expect(hashWordAt('a.com/x#y', 9), isNull);
    expect(hashWordAt('午饭', -1), isNull);
  });

  test('picking a tag removes only its own word', () {
    (String, int) drop(String text, int cursor) =>
        removeHashWord(text, hashWordAt(text, cursor)!);
    expect(drop('午饭 #出', 5), ('午饭', 2));
    expect(drop('午饭 #出 客户', 5), ('午饭 客户', 2));
    expect(drop('一 \n#出\n二', 5), ('一 \n\n二', 3));
    expect(drop('#出客户', 2), ('客户', 0));
    expect(drop('住 #3 号楼 #出', 10), ('住 #3 号楼', 7));
  });
}
