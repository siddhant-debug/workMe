import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';

/// The rep range, set count and weekly goal of the setup page.
void main() {
  List<SetLog> sets(double kg, List<int> reps) => [
    for (final r in reps) SetLog(kg, r),
  ];

  void expectTarget(Target? t, double kg, int reps) {
    expect(t!.weightKg, kg);
    expect(t.reps, reps);
  }

  group('next target', () {
    test('passing the defaults gives the same targets as passing none', () {
      for (final last in [
        sets(60, [10, 10, 10]),
        sets(60, [10, 10, 9]),
        sets(60, [10, 10]),
        sets(60, [12, 11, 10, 3]),
      ]) {
        final a = nextTarget(last)!;
        final b = nextTarget(last, repsLow: 8, repsHigh: 10, sets: 3)!;
        expect((b.weightKg, b.reps), (a.weightKg, a.reps));
      }
      expect(nextTarget([], repsLow: 6, repsHigh: 12, sets: 2), isNull);
    });

    test('6 to 12: the weight goes up only at 12, then restarts at 6', () {
      expectTarget(
        nextTarget(sets(60, [12, 12, 12]), repsLow: 6, repsHigh: 12),
        62.5,
        6,
      );
      expectTarget(
        nextTarget(sets(60, [12, 12, 11]), repsLow: 6, repsHigh: 12),
        60,
        12,
      );
      expectTarget(
        nextTarget(sets(60, [10, 10, 10]), repsLow: 6, repsHigh: 12),
        60,
        12,
      );
    });

    test('2 sets', () {
      expectTarget(nextTarget(sets(60, [10, 10]), sets: 2), 62.5, 8);
      expectTarget(nextTarget(sets(60, [10]), sets: 2), 60, 10);
    });

    test('1 set and 8 sets', () {
      expectTarget(nextTarget(sets(60, [10]), sets: 1), 62.5, 8);
      expectTarget(nextTarget(sets(60, List.filled(7, 10)), sets: 8), 60, 10);
      expectTarget(nextTarget(sets(60, List.filled(8, 10)), sets: 8), 62.5, 8);
    });

    test('a single rep count: low and high are the same', () {
      expectTarget(
        nextTarget(sets(60, [5, 5, 5]), repsLow: 5, repsHigh: 5),
        62.5,
        5,
      );
      expectTarget(
        nextTarget(sets(60, [5, 5, 4]), repsLow: 5, repsHigh: 5),
        60,
        5,
      );
    });

    test('the step still follows the equipment', () {
      expectTarget(
        nextTarget(sets(40, [12, 12]), step: 5, repsHigh: 12, sets: 2),
        45,
        8,
      );
    });
  });

  group('share of sets that reached the low end', () {
    final done = sets(40, [10, 9, 6, 5]);

    test('8 unless told otherwise', () {
      expect(shareOfSetsAtLeast8(done), 0.5);
      expect(shareOfSetsAtLeast8(done, reps: 8), 0.5);
    });

    test('other rep counts', () {
      expect(shareOfSetsAtLeast8(done, reps: 6), 0.75);
      expect(shareOfSetsAtLeast8(done, reps: 10), 0.25);
      expect(shareOfSetsAtLeast8([], reps: 6), 0);
    });
  });

  group('weekly goal 2 and 7', () {
    // Wednesday 16 Dec 2026.
    final today = DateTime(2026, 12, 16);
    List<DateTime> week(int monday, int n) => [
      for (var i = 0; i < n; i++) DateTime(2026, 12, monday + i, 9),
    ];

    test('streak', () {
      final dates = [...week(7, 2), ...week(14, 2)];
      expect(weekStreak(dates, today, goal: 2), 2);
      expect(streakDays(dates, today, goal: 2), 4);
      expect(weekStreak(dates, today, goal: 7), 0);
      expect(weekStreak(week(7, 7), today, goal: 7), 1);
      expect(weekStreak(week(7, 6), today, goal: 7), 0);
      expect(streakDays(week(7, 7), today, goal: 7), 7);
    });
  });
}
