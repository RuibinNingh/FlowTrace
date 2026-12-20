import 'package:characters/characters.dart';

final _spaceOrControl = RegExp(r'[\p{Z}\p{Cc}\p{Cs}]', unicode: true);
final _visible = RegExp(r'[^\p{Z}\p{C}\p{M}]', unicode: true);

/// Exactly one visible grapheme, at most eight UTF-16 code units on every client.
bool validCategoryGlyph(Object? value) =>
    value is String &&
    value.length <= 8 &&
    !_spaceOrControl.hasMatch(value) &&
    _visible.hasMatch(value) &&
    value.characters.length == 1;
