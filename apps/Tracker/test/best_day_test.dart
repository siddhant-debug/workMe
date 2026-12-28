import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/best_day.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';

SessionSets on(int day, List<(double, int)> sets) => (
  date: DateTime(2026, 12, day),
  sets: [for (final (kg, reps) in sets) SetLog(kg, reps)],
);

void main() {
  test('no sessions give no day', () {
    expect(bestSetDate([]), isNull);
  });

  test('the day of the heaviest set, then of the most reps', () {
    expect(
      bestSetDate([
        on(1, [(50, 8)]),
        on(8, [(55, 6), (50, 10)]),
        on(15, [(52.5, 10)]),
      ]),
      DateTime(2026, 12, 8),
    );
    expect(
      bestSetDate([
        on(1, [(50, 10)]),
        on(8, [(50, 8)]),
      ]),
      DateTime(2026, 12, 1),
    );
  });

  test('the same best set twice: the later day', () {
    expect(
      bestSetDate([
        on(1, [(50, 8)]),
        on(8, [(50, 8)]),
      ]),
      DateTime(2026, 12, 8),
    );
  });
}
