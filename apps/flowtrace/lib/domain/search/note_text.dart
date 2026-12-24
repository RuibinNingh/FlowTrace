/// Rules for notes that may span several lines, and for turning a typed `#word`
/// into a tag. Nothing here changes a note unless the user picks a tag.
library;

import 'bill_search.dart';

/// Line breaks are stored as `\n` only; the user's own blank lines are kept.
String normalizeNote(String note) =>
    note.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// The single line shown in lists: the first line that matches [words], or else
/// the first line with text. An ellipsis tells that there is more.
String noteLine(String note, {Iterable<String> words = const []}) {
  if (!note.contains('\n') && !note.contains('\r')) return note.trim();
  final lines = [
    for (final line in normalizeNote(note).split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (lines.isEmpty) return '';
  final line = lines.firstWhere(
    (line) => searchHighlights(line, words).isNotEmpty,
    orElse: () => lines.first,
  );
  return lines.length == 1 ? line : '$line …';
}

/// A `#word` that ends at the cursor. [start] is the position of the `#`.
typedef HashWord = ({int start, int end, String word});

final _hash = RegExp(r'[#＃]([^\s#＃]*)$');

HashWord? hashWordAt(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final match = _hash.firstMatch(text.substring(0, cursor));
  if (match == null) return null;
  // `C#` and links such as `a.com/x#y` are ordinary text.
  if (match.start > 0 &&
      RegExp('[A-Za-z0-9/_]').hasMatch(text[match.start - 1])) {
    return null;
  }
  return (start: match.start, end: cursor, word: match.group(1)!);
}

/// The note without [hash], and where the cursor belongs afterwards. A space
/// that only separated the tag from the text goes with it.
(String, int) removeHashWord(String text, HashWord hash) {
  var before = text.substring(0, hash.start);
  final after = text.substring(hash.end);
  if (after.isEmpty || RegExp(r'^[ \t\n]').hasMatch(after)) {
    before = before.replaceFirst(RegExp(r'[ \t]+$'), '');
  }
  return (before + after, before.length);
}
