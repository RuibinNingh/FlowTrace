import '../../core/money/money.dart';
import '../../domain/assets/asset_totals.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../ledger/ledger_models.dart';

/// Balances at the end of each day, counted back from today's.
///
/// Same rules as the history in `contracts/assets-v1.md`: an account without
/// an opening date, or with a movement before it, has no history; before that
/// date it is not part of the total. The last day is always the balance of
/// right now, including anything already dated later.
final class AssetDays {
  AssetDays({
    required this.today,
    required List<AssetPosition> positions,
    required Map<String, String?> openings,
    required Map<String, List<LedgerMovement>> movements,
    required AssetTotals now,
    required AssetTotals Function(List<AssetPosition> positions, String day)
    value,
    int most = 184,
  }) {
    final known = <String, String>{};
    for (final position in positions) {
      final opening = openings[position.id], moves = movements[position.id];
      if (opening != null &&
          moves != null &&
          opening.compareTo(today) <= 0 &&
          !moves.any((move) => move.day.compareTo(opening) < 0)) {
        known[position.id] = opening;
      }
    }
    if (known.isEmpty) return;
    final earliest = known.values.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final end = businessDate(today);
    final length = end.difference(businessDate(earliest)).inDays + 1;
    final count = length > most ? most : length;
    days = List.unmodifiable([
      for (var i = count - 1; i >= 0; i--)
        isoBusinessDate(DateTime.utc(end.year, end.month, end.day - i)),
    ]);
    final at = {for (final (i, day) in days.indexed) day: i};
    for (final position in positions) {
      final opening = known[position.id];
      if (opening == null) continue;
      final moved = List.filled(count, BigInt.zero);
      for (final move in movements[position.id]!) {
        // Later than today counts as part of right now.
        final i = move.day.compareTo(today) > 0 ? count - 1 : at[move.day];
        if (i != null) moved[i] += move.minor;
      }
      final line = List<BigInt?>.filled(count, null);
      var left = position.balance!.minor;
      for (var i = count - 1; i >= 0; i--) {
        if (days[i].compareTo(opening) < 0) break;
        line[i] = left;
        left -= moved[i];
      }
      _accounts[position.id] = List.unmodifiable(line);
    }
    final counted = positions.where((p) => p.includeInNetAssets).toList();
    if (counted.isEmpty || counted.any((p) => !known.containsKey(p.id))) return;
    totals = List.unmodifiable([
      for (final (i, day) in days.indexed)
        if (i == count - 1)
          now.net?.minor
        else
          () {
            final open = [
              for (final p in counted)
                if (_accounts[p.id]![i] case final minor?)
                  AssetPosition(
                    id: p.id,
                    balance: Money(
                      p.balance!.currency,
                      p.balance!.currencyScale,
                      minor,
                    ),
                    kind: p.kind,
                  ),
            ];
            return open.isEmpty ? null : value(open, day).net?.minor;
          }(),
    ]);
  }

  final String today;

  /// Up to today; empty when nothing can be proven.
  List<String> days = const [];

  /// Null on days without a provable total.
  List<BigInt?> totals = const [];
  final _accounts = <String, List<BigInt?>>{};

  /// Null on days before the account was opened; null for an account whose
  /// history cannot be proven.
  List<BigInt?>? account(String id) => _accounts[id];

  /// The unbroken run of days that ends today, as an index into [days]; what
  /// can be drawn as one line.
  static int runFrom(List<BigInt?> line) {
    var i = line.length;
    while (i > 0 && line[i - 1] != null) {
      i--;
    }
    return i;
  }
}
