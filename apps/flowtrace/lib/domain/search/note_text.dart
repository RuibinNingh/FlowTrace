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

/// The first line that is not blank, without a mark for further lines.
String firstNoteLine(String note) {
  for (final line in normalizeNote(note).split('\n')) {
    if (line.trim().isNotEmpty) return line.trim();
  }
  return '';
}
