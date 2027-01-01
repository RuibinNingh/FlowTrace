import 'dart:convert';

import 'problem.dart';
import 'problem_words.dart';

/// Whether the server's side of these failures could be added.
enum ServerNotes { none, included, offline, unsupported, off }

final class ProblemReport {
  const ProblemReport({
    required this.at,
    required this.version,
    required this.platform,
    required this.problems,
    required this.activity,
    this.note = '',
    this.sync = '',
    this.server = const {},
    this.notes = ServerNotes.none,
  });

  static const maxBytes = 1024 * 1024;
  static const maxNote = 500;

  final DateTime at;
  final String version, platform, note, sync;
  final List<Problem> problems;
  final List<Map<String, Object?>> activity;

  /// The server's records of failed requests, by request id.
  final Map<String, List<Map<String, Object?>>> server;
  final ServerNotes notes;

  static String _two(int value) => value.toString().padLeft(2, '0');
  static String _zone(DateTime local) {
    final minutes = local.timeZoneOffset.inMinutes;
    return '${minutes < 0 ? '-' : '+'}${_two(minutes.abs() ~/ 60)}:${_two(minutes.abs() % 60)}';
  }

  static String clock(DateTime time) {
    final t = time.toLocal();
    return '${t.year}-${_two(t.month)}-${_two(t.day)} '
        '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
  }

  String get fileName {
    final t = at.toLocal();
    return 'flowtrace-report-${t.year}${_two(t.month)}${_two(t.day)}'
        '-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}.txt';
  }

  /// Readable first, then the same records as JSON lines. When it would be too
  /// large, the oldest activity goes first and problems stay.
  String build() {
    var kept = activity;
    while (true) {
      final text = _compose(kept);
      if (utf8.encode(text).length <= maxBytes || kept.isEmpty) return text;
      kept = kept.sublist((kept.length / 2).ceil());
    }
  }

  String _compose(List<Map<String, Object?>> shown) {
    final out = StringBuffer()
      ..writeln('流迹问题报告')
      ..writeln(
        '版本 $version · $platform · 导出于 ${clock(at)} ${_zone(at.toLocal())}',
      );
    final said = note.trim();
    if (said.isNotEmpty) {
      out.writeln(
        '用户说明：${said.length > maxNote ? said.substring(0, maxNote) : said}',
      );
    }
    if (sync.isNotEmpty) out.writeln('同步：$sync');
    final server = switch (notes) {
      ServerNotes.none => '',
      ServerNotes.included => '已附上服务器自己的记录',
      ServerNotes.offline => '未取得服务器记录：现在连不上或没有登录',
      ServerNotes.unsupported => '未取得服务器记录：服务器版本还不支持',
      ServerNotes.off => '未取得服务器记录：服务器没有开启诊断',
    };
    if (server.isNotEmpty) out.writeln('服务器：$server');
    out.writeln('不含账单内容、金额、备注、图片、密码和网址。');
    if (problems.isEmpty) out.writeln('\n最近 30 天没有出过问题。');
    for (final (index, problem) in problems.indexed) {
      out.writeln();
      _problem(out, index + 1, problem);
    }
    out.writeln('\n最近的活动');
    if (shown.length < activity.length) {
      out.writeln('  （文件太大，舍去了更早的 ${activity.length - shown.length} 条）');
    }
    if (shown.isEmpty) out.writeln('  没有记录');
    for (final value in shown) {
      out.writeln('  ${_line(value)}');
    }
    out
      ..writeln('\n---- 以下是同样的内容，给程序读 ----')
      ..writeln(
        jsonEncode({
          'format': 'flowtrace-problem-report-v2',
          'version': version,
          'platform': platform,
          'exported_utc': at.toUtc().toIso8601String(),
          'server_records': notes.name,
        }),
      );
    for (final problem in problems) {
      out.writeln(
        jsonEncode({
          'problem': problem.toJson(),
          'server': ?this.server[problem.requestId],
        }),
      );
    }
    for (final value in shown) {
      out.writeln(jsonEncode({'activity': value}));
    }
    return out.toString();
  }

  static String _line(Map<String, Object?> value) {
    final time = instant(value['time_utc'])!,
        until = instant(value['until_utc']);
    return '${clock(time)}${until == null ? '' : ' 到 ${clock(until).substring(11)}'}'
        '  ${activityWords(value)}';
  }

  void _problem(StringBuffer out, int number, Problem problem) {
    void row(String name, Object? value) {
      if (value != null && '$value'.isNotEmpty) {
        out.writeln('  ${name.padRight(4, '　')}  $value');
      }
    }

    out.writeln('问题 $number  ${clock(problem.last)}  ${problem.title}');
    row('步骤', problem.where);
    row('原因', problem.reason);
    row(
      '代码',
      [
        if (problem.status != null) 'HTTP ${problem.status}',
        ?problem.code,
        ?problem.type,
      ].join(' '),
    );
    row('位置', problem.frames.join('\n            '));
    if (problem.page != null) row('页面', pageLabels[problem.page]);
    row('请求编号', problem.requestId);
    row('同步操作', problem.operationId);
    if (problem.count > 1) {
      row('次数', '${problem.count} 次，第一次在 ${clock(problem.first)}');
    }
    row(
      '后来',
      problem.resolved == null
          ? '还没有恢复，或没有再试'
          : '${clock(problem.resolved!)} 恢复正常',
    );
    for (final record in server[problem.requestId] ?? const []) {
      _server(row, record);
    }
    if (problem.before.isNotEmpty) {
      row('之前', problem.before.map(_line).join('\n            '));
    }
  }

  static void _server(
    void Function(String, Object?) row,
    Map<String, Object?> record,
  ) {
    row(
      '服务器',
      [
        record['method'],
        record['route'],
        record['status_code'],
        record['code'],
        record['error_type'],
        if (record['cause_type'] != null) '起因 ${record['cause_type']}',
        if (record['sqlstate'] != null) '数据库 ${record['sqlstate']}',
        record['constraint'],
        ...(record['frames'] as List? ?? const []).map(
          (frame) => '\n            $frame',
        ),
      ].nonNulls.join(' '),
    );
  }

  /// Only the known shape of a server record goes into the file.
  static Map<String, List<Map<String, Object?>>> parseServer(Object? records) {
    final result = <String, List<Map<String, Object?>>>{};
    if (records is! List) return result;
    final text = RegExp(r'^[\w/.:{}<>()$ -]{1,200}$');
    for (final raw in records.take(200)) {
      if (raw is! Map) continue;
      final id = identifier(raw['request_id']);
      if (id == null) continue;
      final frames = raw['frames'];
      final value = <String, Object?>{
        for (final key in const [
          'timestamp',
          'event',
          'method',
          'route',
          'code',
          'error_type',
          'cause_type',
          'sqlstate',
          'constraint',
        ])
          if (raw[key] case final String item when text.hasMatch(item))
            key: item,
        'status_code': ?whole(raw['status_code'], 100, 599),
        if (frames is List)
          'frames': frames
              .whereType<String>()
              .where(text.hasMatch)
              .take(10)
              .toList(),
      };
      (result[id] ??= []).add(value);
    }
    return result;
  }
}
