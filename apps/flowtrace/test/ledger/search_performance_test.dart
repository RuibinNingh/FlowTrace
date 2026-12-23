import 'package:flowtrace/data/ledger/ledger_query.dart';
import 'package:flutter_test/flutter_test.dart';

import 'search_fixture.dart';

/// Prints local search times for 10,000 bills. The generous bound only guards
/// against returning to per-keystroke decoding; it is not the release target.
void main() => test('typing does not decode every bill again', () {
  for (final word in ['午饭', '餐饮', '没有这个词', '1', '牛奶 日用']) {
    final view = searchView(10000), times = <int>[];
    var found = 0;
    for (var run = 0; run < 12; run++) {
      final watch = Stopwatch()..start();
      found = queryBills(view, filter: BillFilter(keyword: word)).bills.length;
      times.add(watch.elapsedMicroseconds);
    }
    final first = times.removeAt(0);
    times.sort();
    final median = times[times.length ~/ 2];
    // ignore: avoid_print
    print('$word: $found 笔，首次 ${first / 1000} ms，之后中位数 ${median / 1000} ms');
    expect(median, lessThan(first));
    expect(median, lessThan(200000));
  }
});
