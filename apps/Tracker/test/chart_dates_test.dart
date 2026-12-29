// Which days of the exercise chart get a date under them.
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/chart_dates.dart';

void main() {
  /// Sorted, only session days, the last one always, none too close, and no
  /// day left out that would still fit.
  void check(List<int> days, double minGap) {
    final chosen = chartDateDays(days, minGap: minGap);
    final reason = '$days, gap $minGap: $chosen';
    expect(chosen, orderedEquals([...chosen]..sort()), reason: reason);
    expect(chosen.toSet().length, chosen.length, reason: reason);
    expect(days.toSet().containsAll(chosen), isTrue, reason: reason);
    expect(chosen.last, days.last, reason: reason);
    for (var i = 1; i < chosen.length; i++) {
      expect(
        chosen[i] - chosen[i - 1],
        greaterThanOrEqualTo(minGap),
        reason: reason,
      );
    }
    if (days.last - days.first >= minGap) {
      expect(chosen.first, days.first, reason: reason);
    }
    for (final d in days) {
      expect(
        chosen.any((c) => (c - d).abs() < minGap),
        isTrue,
        reason: 'day $d would fit. $reason',
      );
    }
  }

  test('one session', () {
    expect(chartDateDays([0], minGap: 5), [0]);
  });

  test('two sessions on one day share one date', () {
    expect(chartDateDays([0, 0], minGap: 1), [0]);
    expect(chartDateDays([0, 9, 9], minGap: 3), [0, 9]);
  });

  test('sessions far apart all get a date', () {
    expect(chartDateDays([0, 10, 20, 30], minGap: 5), [0, 10, 20, 30]);
  });

  test('days exactly the gap apart both fit', () {
    expect(chartDateDays([0, 5], minGap: 5), [0, 5]);
  });

  test('the first is left out when it would touch the last', () {
    expect(chartDateDays([0, 2], minGap: 5), [2]);
  });

  test('the first wins over the ones after it', () {
    expect(chartDateDays([0, 1, 2, 10], minGap: 5), [0, 10]);
  });

  test('a gap under a day gives every day one date', () {
    expect(chartDateDays([0, 1, 1, 2], minGap: 0.2), [0, 1, 2]);
    expect(chartDateDays([0, 0], minGap: 0), [0]);
  });

  test('many close together', () {
    final daily = [for (var i = 0; i < 60; i++) i];
    for (final gap in [1.0, 2.5, 7.0, 13.3, 59.0, 80.0]) {
      check(daily, gap);
    }
    check([0, 1, 2, 3, 30, 31, 32, 60, 61, 90], 8);
  });
}
