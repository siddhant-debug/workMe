import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/week_total.dart';

void main() {
  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);
  DatedSets at(int day, List<SetLog> sets) =>
      (start: DateTime(2026, 12, day, 9), sets: sets);

  test('adds the sessions from Monday to Sunday of the week', () {
    final total = weekTotal([
      at(13, [const SetLog(100, 10)]),
      at(14, [const SetLog(40, 10)]),
      at(16, [const SetLog(12.5, 10), const SetLog(0, 8)]),
      at(21, [const SetLog(100, 10)]),
    ], now);
    expect(total.volumeKg, 525);
    expect(total.sessions, 2);
  });

  test('an empty week is zero', () {
    final total = weekTotal([
      at(13, [const SetLog(100, 10)]),
    ], now);
    expect(total.volumeKg, 0);
    expect(total.sessions, 0);
  });
}
