import 'dart:async';
import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/config/data_space.dart';
import '../../core/network/api_failure.dart';
import '../local/local_repository.dart';
import 'failure_trace.dart';
import 'problem.dart';

/// What went wrong on this device, and what was happening just before.
///
/// Problems are kept apart from ordinary activity, so an hour of successful
/// synchronization can never push a failure out. Both are best-effort: they
/// never decide whether a bill was saved, and hold no amount, note, name,
/// password, address or exception text.
final class ClientDiagnostics {
  ClientDiagnostics(this.local, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final LocalRepository local;
  final DateTime Function() _now;

  static const maxActivity = 300;
  static const maxActivityBytes = 96 * 1024;
  static const maxProblems = 50;
  static const maxProblemBytes = 256 * 1024;
  static const keep = Duration(days: 30);

  /// The same failure within this time is one problem that happened again.
  static const sameProblem = Duration(hours: 24);
  static const _burst = Duration(seconds: 5);

  static const events = {
    'http_response',
    'attachment_staged',
    'attachment_ready',
    'attachment_upload_failed',
    'attachment_downloaded',
    'scope_revoked',
    'sync_completed',
    'sync_failed',
    'sync_conflict',
    'sync_receipt',
    'page_opened',
    'change_saved',
  };

  /// Ordinary successes. A run of the same one becomes a single line.
  static const _routine = {
    'http_response',
    'attachment_staged',
    'attachment_ready',
    'attachment_downloaded',
    'sync_completed',
    'sync_receipt',
  };
  static const _categories = {
    'health',
    'identity',
    'books',
    'sync',
    'attachments',
    'admin',
    'dataTools',
    'other',
  };
  static const _methods = {'GET', 'POST', 'PUT', 'PATCH', 'DELETE'};
  static const _ids = Uuid();

  /// The user moved on; nothing is broken.
  static const _expected = {'identity_changed', 'sync_busy', 'busy'};

  /// Before signing in, the drafts space counts as the device itself.
  static String _area(DataSpace? space) =>
      space != null && space.verified ? space.id : 'device';
  static String _activityKey(String area) => 'diagnostics.v2.$area.activity';
  static String _problemKey(String area) => 'diagnostics.v2.$area.problems';

  // Known to have nothing unresolved, so a success needs no database read.
  final _calm = <String>{};
  final _last = <String, DateTime>{};
  final _again = <String, (String, int)>{};

  // --------------------------------------------------------------- activity

  static Map<String, Object?>? _activity(Object? raw) {
    if (raw is! Map || !events.contains(raw['event'])) return null;
    final time = instant(raw['time_utc']);
    if (time == null) return null;
    final until = instant(raw['until_utc']);
    return Map.unmodifiable(<String, Object?>{
      'time_utc': time.toIso8601String(),
      if (until != null) 'until_utc': until.toIso8601String(),
      'event': raw['event'],
      if (_categories.contains(raw['category'])) 'category': raw['category'],
      if (_methods.contains(raw['method'])) 'method': raw['method'],
      if (pageLabels.containsKey(raw['page'])) 'page': raw['page'],
      'code': ?word(raw['code']),
      'status': ?whole(raw['status'], 100, 599),
      'duration_ms': ?whole(raw['duration_ms'], 0, 86400000),
      'count': ?whole(raw['count'], 2, 1000000),
      'request_id': ?identifier(raw['request_id']),
      'operation_id': ?identifier(raw['operation_id']),
      'scope_id': ?identifier(raw['scope_id']),
      'entity_id': ?identifier(raw['entity_id']),
    });
  }

  static bool _isRoutine(Map<String, Object?> value) =>
      _routine.contains(value['event']) &&
      value['code'] == null &&
      (value['status'] as int? ?? 200) < 300;

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) => const [
    'event',
    'category',
    'method',
    'status',
  ].every((key) => a[key] == b[key]);

  Future<bool> recordQuietly(
    DataSpace? space,
    String event, {
    String? operationId,
    String? requestId,
    String? scopeId,
    String? entityId,
    String? code,
    int? status,
    int? durationMs,
    String? category,
    String? method,
    String? page,
  }) async {
    final next = _activity({
      'time_utc': _now().toUtc().toIso8601String(),
      'event': event,
      'operation_id': operationId,
      'request_id': requestId,
      'scope_id': scopeId,
      'entity_id': entityId,
      'code': code,
      'status': status,
      'duration_ms': durationMs,
      'category': category,
      'method': method,
      'page': page,
    });
    if (next == null) return false;
    try {
      final key = _activityKey(_area(space));
      await local.database.atomicWrite(() async {
        final records = _list(await local.readSetting(key), _activity);
        var merged = false;
        if (_isRoutine(next)) {
          for (var i = records.length - 1; i >= 0; i--) {
            final prior = records[i];
            if (!_isRoutine(prior)) break;
            if (!_same(prior, next)) continue;
            records[i] = {
              for (final entry in prior.entries)
                if (!entry.key.endsWith('_id')) entry.key: entry.value,
              'until_utc': next['time_utc'],
              'count': (prior['count'] as int? ?? 1) + 1,
            };
            merged = true;
            break;
          }
        }
        if (!merged) records.add(next);
        await local.writeSetting(
          key,
          _fit(records, maxActivity, maxActivityBytes),
        );
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, Object?>>> read(DataSpace? space) async =>
      List.unmodifiable(
        _list(await local.readSetting(_activityKey(_area(space))), _activity),
      );

  // --------------------------------------------------------------- problems

  /// Keeps where and why something failed. Never throws.
  Future<bool> problem(
    DataSpace? space, {
    required ProblemKind kind,
    String step = 'unknown',
    Object? error,
    StackTrace? stack,
    String? code,
    int? status,
    String? requestId,
    String? operationId,
    String? page,
    int? row,
    String? field,
  }) async {
    try {
      final api = error is ApiFailure ? error : null;
      if (_expected.contains(code ?? api?.code)) return false;
      final offline = api?.offline == true || networkCauses.contains(code);
      final cause = offline ? api?.cause ?? code ?? 'unreachable' : null;
      final now = _now().toUtc();
      final next = Problem.tryParse({
        'id': _ids.v4(),
        'kind': (offline ? ProblemKind.network : kind).name,
        'step': step,
        'code': cause ?? code ?? api?.code,
        'status': status ?? api?.status,
        'type': error == null || api != null ? null : failureType(error),
        'frames': stack == null ? null : failureFrames(stack),
        'request_id': requestId ?? api?.requestId,
        'operation_id': operationId,
        'page': page,
        'row': row,
        'field': field,
        'first_utc': now.toIso8601String(),
        'last_utc': now.toIso8601String(),
        'count': 1,
      });
      if (next == null) return false;
      final area = _area(space), burst = '$area/${next.signature}';
      final before = _last[burst];
      // A broken layout fails on every frame. Count those, write them once.
      if (before != null && now.difference(before).abs() < _burst) {
        final skipped = _again[burst];
        _again[burst] = (next.signature, (skipped?.$2 ?? 0) + 1);
        return true;
      }
      if (_last.length > 200) _last.clear();
      _last[burst] = now;
      _calm.removeWhere((key) => key.startsWith('$area/'));
      final skipped = _again.remove(burst)?.$2 ?? 0;
      await local.database.atomicWrite(() async {
        final around = _list(
          await local.readSetting(_activityKey(area)),
          _activity,
        );
        final all = await _stored(area);
        // Being offline is a daily event; it stays one line for the month.
        final window = next.kind == ProblemKind.network ? keep : sameProblem;
        final at = all.indexWhere(
          (p) =>
              p.signature == next.signature &&
              now.difference(p.last).abs() < window,
        );
        final prior = at < 0 ? null : all.removeAt(at);
        all.add(
          next.after(
            prior,
            skipped: skipped,
            before: around.length <= 15
                ? around
                : around.sublist(around.length - 15),
          ),
        );
        await _store(area, all);
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The same thing has worked since.
  Future<void> resolved(DataSpace? space, Set<ProblemKind> kinds) async {
    final area = _area(space);
    if (_calm.contains('$area/$kinds')) return;
    try {
      await local.database.atomicWrite(() async {
        final all = await _stored(area);
        final now = _now().toUtc();
        var changed = false;
        for (var i = 0; i < all.length; i++) {
          if (all[i].resolved != null || !kinds.contains(all[i].kind)) continue;
          all[i] = all[i].resolvedAt(now);
          changed = true;
        }
        if (changed) await _store(area, all);
      });
      _calm.add('$area/$kinds');
    } catch (_) {
      // A later success tries again.
    }
  }

  /// Newest first: this account's, and those from before signing in.
  Future<List<Problem>> problems(DataSpace? space) async {
    final all = [
      for (final area in {_area(space), 'device'})
        for (final problem in await _stored(area))
          problem.again(_again['$area/${problem.signature}']?.$2 ?? 0),
    ];
    return all..sort((a, b) => b.last.compareTo(a.last));
  }

  Future<List<Problem>> _stored(String area) async {
    final oldest = _now().toUtc().subtract(keep);
    return [
      for (final problem in _list(
        await local.readSetting(_problemKey(area)),
        (raw) => Problem.tryParse(raw, activity: _activity),
      ))
        if (problem.last.isAfter(oldest)) problem,
    ];
  }

  Future<void> _store(String area, List<Problem> all) async {
    all.sort((a, b) => a.last.compareTo(b.last));
    await local.writeSetting(
      _problemKey(area),
      _fit([for (final p in all) p.toJson()], maxProblems, maxProblemBytes),
    );
  }

  // ---------------------------------------------------------------- storage

  static List<T> _list<T extends Object>(
    String? raw,
    T? Function(Object?) parse,
  ) {
    if (raw == null || raw.length > maxProblemBytes * 2) return [];
    try {
      final items = jsonDecode(raw);
      return items is List ? items.map(parse).whereType<T>().toList() : [];
    } catch (_) {
      return [];
    }
  }

  static String _fit(List<Object?> records, int count, int bytes) {
    var from = records.length > count ? records.length - count : 0;
    final encoded = [for (final record in records) jsonEncode(record)];
    var size = 2;
    for (var i = encoded.length - 1; i >= from; i--) {
      size += utf8.encode(encoded[i]).length + 1;
      if (size > bytes) {
        from = i + 1;
        break;
      }
    }
    return '[${encoded.sublist(from).join(',')}]';
  }
}
