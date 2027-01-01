import 'failure_trace.dart';

enum ProblemKind { sync, rejected, request, network, import, page, program }

/// Why no answer arrived; see `ApiFailure.cause`.
const networkCauses = {'timeout', 'unreachable', 'certificate', 'interrupted'};

/// Places a problem may name. Anything else is left out, so an invitation or
/// an id in a route can never be written down.
const pageLabels = {
  '/': '首页',
  'ledger': '流水',
  'stats': '统计',
  'entry': '记一笔',
  'assets': '资产',
  'me': '我的',
  '/diagnostics': '问题报告',
  '/settings': '设置',
  '/data-tools': '导入与导出',
  '/ai-access': '连接 AI',
  '/account': '账号',
  '/sync': '同步',
};

final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
);
final _word = RegExp(r'^[a-z0-9_.]{1,64}$');
final _type = RegExp(r'^[A-Za-z_][\w:<>$]{0,79}$');
final _field = RegExp(r'^[A-Za-z_\u4e00-\u9fff]{1,20}$');

String? identifier(Object? value) =>
    value is String && _uuid.hasMatch(value) ? value : null;
String? word(Object? value) =>
    value is String && _word.hasMatch(value) ? value : null;
int? whole(Object? value, int least, int most) =>
    value is int && value >= least && value <= most ? value : null;
DateTime? instant(Object? value) {
  if (value is! String || value.length > 32) return null;
  final time = DateTime.tryParse(value);
  return time == null || !time.isUtc || time.year < 1970 || time.year > 2100
      ? null
      : time;
}

final class Problem {
  const Problem._({
    required this.id,
    required this.kind,
    required this.step,
    required this.first,
    required this.last,
    required this.count,
    required this.frames,
    required this.before,
    this.resolved,
    this.code,
    this.status,
    this.type,
    this.requestId,
    this.operationId,
    this.page,
    this.row,
    this.field,
  });

  final String id, step;
  final ProblemKind kind;
  final DateTime first, last;
  final DateTime? resolved;
  final int count;
  final String? code, type, requestId, operationId, page, field;
  final int? status, row;
  final List<String> frames;

  /// What was going on until then, oldest first.
  final List<Map<String, Object?>> before;

  String get signature => kind == ProblemKind.network
      ? '${kind.name}|$code'
      : [
          kind.name,
          step,
          code,
          status,
          type,
          frames.firstOrNull,
          if (kind == ProblemKind.page) page,
          if (kind == ProblemKind.rejected) operationId,
        ].join('|');

  /// Every value is checked again whenever it is read back.
  static Problem? tryParse(
    Object? raw, {
    Map<String, Object?>? Function(Object?)? activity,
  }) {
    if (raw is! Map) return null;
    final id = identifier(raw['id']);
    final kind = ProblemKind.values
        .where((v) => v.name == raw['kind'])
        .firstOrNull;
    final first = instant(raw['first_utc']), last = instant(raw['last_utc']);
    if (id == null || kind == null || first == null || last == null) {
      return null;
    }
    final type = raw['type'], field = raw['field'];
    return Problem._(
      id: id,
      kind: kind,
      step: word(raw['step']) ?? 'unknown',
      first: first,
      last: last,
      resolved: instant(raw['resolved_utc']),
      count: whole(raw['count'], 1, 1000000) ?? 1,
      code: word(raw['code']),
      status: whole(raw['status'], 100, 599),
      type: type is String && _type.hasMatch(type) ? type : null,
      requestId: identifier(raw['request_id']),
      operationId: identifier(raw['operation_id']),
      page: pageLabels.containsKey(raw['page']) ? raw['page'] as String : null,
      row: whole(raw['row'], 1, 1000000),
      field: field is String && _field.hasMatch(field) ? field : null,
      frames: List.unmodifiable(
        (raw['frames'] is List ? raw['frames'] as List : const [])
            .whereType<String>()
            .where(frameShape.hasMatch)
            .take(maxFrames),
      ),
      before: List.unmodifiable(
        activity == null || raw['before'] is! List
            ? const <Map<String, Object?>>[]
            : (raw['before'] as List)
                  .map(activity)
                  .whereType<Map<String, Object?>>()
                  .take(15),
      ),
    );
  }

  Problem _copy({
    String? id,
    DateTime? first,
    DateTime? resolved,
    int? count,
    List<Map<String, Object?>>? before,
  }) => Problem._(
    id: id ?? this.id,
    kind: kind,
    step: step,
    first: first ?? this.first,
    last: last,
    resolved: resolved,
    count: count ?? this.count,
    frames: frames,
    before: before ?? this.before,
    code: code,
    status: status,
    type: type,
    requestId: requestId,
    operationId: operationId,
    page: page,
    row: row,
    field: field,
  );

  /// This happening, counted together with the earlier ones.
  Problem after(
    Problem? prior, {
    required int skipped,
    required List<Map<String, Object?>> before,
  }) => _copy(
    id: prior?.id,
    first: prior?.first,
    count: (prior?.count ?? 0) + 1 + skipped,
    before: before,
  );

  Problem resolvedAt(DateTime time) => _copy(resolved: time);
  Problem again(int more) =>
      more == 0 ? this : _copy(resolved: resolved, count: count + more);

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'step': step,
    'code': ?code,
    'status': ?status,
    'type': ?type,
    if (frames.isNotEmpty) 'frames': frames,
    'request_id': ?requestId,
    'operation_id': ?operationId,
    'page': ?page,
    'row': ?row,
    'field': ?field,
    'first_utc': first.toIso8601String(),
    'last_utc': last.toIso8601String(),
    if (resolved != null) 'resolved_utc': resolved!.toIso8601String(),
    'count': count,
    if (before.isNotEmpty) 'before': before,
  };
}
