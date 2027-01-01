import 'dart:async';

import 'package:sqlite3/common.dart' show SqliteException;

/// The class of an error. Its message is never read: it can carry an amount,
/// a note or a query.
String failureType(Object error) => switch (error) {
  // Named here because a Web release shortens class names.
  FormatException() => 'FormatException',
  TimeoutException() => 'TimeoutException',
  SqliteException() => 'SqliteException${error.extendedResultCode}',
  RangeError() => 'RangeError',
  ArgumentError() => 'ArgumentError',
  StateError() => 'StateError',
  UnsupportedError() => 'UnsupportedError',
  ConcurrentModificationError() => 'ConcurrentModificationError',
  NoSuchMethodError() => 'NoSuchMethodError',
  AssertionError() => 'AssertionError',
  TypeError() => 'TypeError',
  _ => error.runtimeType.toString(),
};

const maxFrames = 10;
final _dart = RegExp(
  r'^#\d+\s+(.{1,200}?) \(package:([a-z0-9_]+)/([\w/.]{1,120}\.dart):(\d+)(?::\d+)?\)',
);
final _script = RegExp(r'([\w.-]{1,60}\.js):(\d+):(\d+)');
final frameShape = RegExp(
  r'^[\w/.-]{1,140}:\d{1,7}(:\d{1,7})?( [\w.<>= ]{1,120})?$',
);

/// Positions in this app's own code, newest first. When it has none, such as
/// a layout failure, the nearest framework positions are kept instead.
List<String> failureFrames(StackTrace stack) {
  final own = <String>[], other = <String>[];
  var lines = 0;
  for (final line in stack.toString().split('\n')) {
    if (++lines > 400 || own.length == maxFrames) break;
    if (_dart.firstMatch(line) case final match?) {
      final mine = match[2] == 'flowtrace';
      final name = match[1]!
          .replaceAll('<anonymous closure>', '<fn>')
          .replaceAll(RegExp(r'[^\w.<>= ]'), '');
      final frame =
          '${mine ? '' : '${match[2]}/'}${match[3]}:${match[4]}'
          '${name.isEmpty ? '' : ' ${name.length > 120 ? name.substring(0, 120) : name}'}';
      (mine ? own : other).add(frame);
    } else if (_script.firstMatch(line) case final match?) {
      // The address before the file name is left out.
      own.add('${match[1]}:${match[2]}:${match[3]}');
    }
  }
  return [
    for (final frame in own.isEmpty ? other.take(3) : own)
      if (frameShape.hasMatch(frame)) frame,
  ];
}
