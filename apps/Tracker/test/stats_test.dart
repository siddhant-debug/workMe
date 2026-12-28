import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';

typedef S = ({DateTime date, List<SetLog> sets});

void main() {
  group('volume', () {
    test('sums weight x reps', () {
      expect(volumeKg(const [SetLog(60, 8), SetLog(62.5, 8)]), 980);
    });
    test('empty is 0', () {
      expect(volumeKg([]), 0);
    });
  });

  group('share of sets with 8+ reps', () {
    test('3 of 4 sets', () {
      final sets = const [
        SetLog(60, 8),
        SetLog(60, 10),
        SetLog(60, 7),
        SetLog(60, 9),
      ];
      expect(shareOfSetsAtLeast8(sets), 0.75);
    });
    test('no sets is 0', () {
      expect(shareOfSetsAtLeast8([]), 0);
    });
  });

  group('best set', () {
    test('heaviest weight, then most reps at that weight', () {
      final b = bestSet(const [
        SetLog(60, 8),
        SetLog(62.5, 6),
        SetLog(62.5, 8),
        SetLog(55, 12),
      ]);
      expect(b!.weightKg, 62.5);
      expect(b.reps, 8);
    });
    test('empty gives null', () {
      expect(bestSet([]), isNull);
    });
  });

  group('week start', () {
    test('Monday of the same week (Sat 19 Dec 2026)', () {
      expect(weekStart(DateTime(2026, 12, 19, 15, 30)), DateTime(2026, 12, 14));
    });
    test('a Monday is its own week start', () {
      expect(weekStart(DateTime(2026, 12, 14)), DateTime(2026, 12, 14));
    });
  });

  group('week streak (goal 5 sessions)', () {
    List<DateTime> week(DateTime monday, int n) => [
      for (var i = 0; i < n; i++) monday.add(Duration(days: i)),
    ];

    final today = DateTime(2026, 12, 19); // Saturday
    final w0 = DateTime(2026, 12, 14);
    final w1 = DateTime(2026, 12, 7);
    final w2 = DateTime(2026, 11, 30);
    final w3 = DateTime(2026, 11, 23);

    test('this week met plus two before', () {
      final dates = [...week(w0, 5), ...week(w1, 6), ...week(w2, 5)];
      expect(weekStreak(dates, today), 3);
    });
    test('this week not met yet does not break the streak', () {
      final dates = [...week(w0, 3), ...week(w1, 5), ...week(w2, 5)];
      expect(weekStreak(dates, today), 2);
    });
    test('a missed week ends the streak', () {
      final dates = [...week(w0, 5), ...week(w1, 4), ...week(w2, 5)];
      expect(weekStreak(dates, today), 1);
    });
    test('no sessions is 0', () {
      expect(weekStreak([], today), 0);
      expect(streakDays([], today), 0);
    });
    test('streak days run from its first week to today', () {
      // w3 is before the streak: w2 was missed.
      final old = [...week(w3, 5), ...week(w2, 4)];
      expect(streakDays([...old, ...week(w1, 5), ...week(w0, 3)], today), 8);
      expect(streakDays([...old, ...week(w1, 5), ...week(w0, 5)], today), 10);
    });
    test('two sessions on one day are one streak day', () {
      final evening = w0.add(const Duration(hours: 19));
      expect(streakDays([...week(w0, 5), evening], today), 5);
    });
    test('days without a streak are not counted', () {
      expect(streakDays(week(w0, 3), today), 0);
    });
    test('six sessions in a week still count once', () {
      final dates = [...week(w0, 6), ...week(w1, 6), ...week(w3, 5)];
      expect(weekStreak(dates, today), 2);
    });
  });

  group('weekly totals', () {
    S s(DateTime d, List<SetLog> sets) => (date: d, sets: sets);

    final today = DateTime(2026, 12, 16, 18); // Wednesday

    test('one bucket per week, oldest first, this week last', () {
      final t = weeklyTotals([], today, 3);
      expect(t.map((b) => b.start).toList(), [
        DateTime(2026, 11, 30),
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 14),
      ]);
    });

    test('empty weeks are zero, not skipped', () {
      final t = weeklyTotals([], today, 2);
      expect(t.map((b) => b.volumeKg), [0, 0]);
      expect(t.map((b) => b.sets), [0, 0]);
      expect(t.map((b) => b.sessions), [0, 0]);
    });

    test('adds volume, sets and sessions inside a week', () {
      final t = weeklyTotals(
        [
          s(DateTime(2026, 12, 8, 9), const [SetLog(50, 10), SetLog(50, 8)]),
          s(DateTime(2026, 12, 11, 9), const [SetLog(52.5, 6)]),
        ],
        today,
        2,
      );
      expect(t[0].volumeKg, 900 + 315);
      expect(t[0].sets, 3);
      expect(t[0].sessions, 2);
      expect(t[1].sessions, 0);
    });

    test('Sunday night is the old week, Monday 00:00 the new one', () {
      final t = weeklyTotals(
        [
          s(DateTime(2026, 12, 13, 23, 59), const [SetLog(40, 10)]),
          s(DateTime(2026, 12, 14, 0, 0), const [SetLog(40, 5)]),
        ],
        today,
        2,
      );
      expect(t[0].volumeKg, 400);
      expect(t[1].volumeKg, 200);
    });

    test('sessions before the first week are left out', () {
      final t = weeklyTotals(
        [
          s(DateTime(2026, 11, 29, 9), const [SetLog(40, 10)]),
        ],
        today,
        2,
      );
      expect(t.map((b) => b.sessions), [0, 0]);
    });

    test('a bodyweight set counts as a set but adds no volume', () {
      final t = weeklyTotals(
        [
          s(DateTime(2026, 12, 15, 9), const [SetLog(0, 10)]),
        ],
        today,
        1,
      );
      expect(t[0].volumeKg, 0);
      expect(t[0].sets, 1);
      expect(t[0].sessions, 1);
    });

    test('daily: seven days Monday to Sunday of this week', () {
      final t = dailyTotals(
        [
          s(DateTime(2026, 12, 14, 9), const [SetLog(50, 10)]),
          s(DateTime(2026, 12, 16, 9), const [SetLog(50, 8)]),
        ],
        today,
      );
      expect(t.length, 7);
      expect(t.first.start, DateTime(2026, 12, 14));
      expect(t.last.start, DateTime(2026, 12, 20));
      expect(t[0].volumeKg, 500);
      expect(t[1].sessions, 0);
      expect(t[2].volumeKg, 400);
    });
  });

  group('estimated 1RM', () {
    test('Epley: weight x (1 + reps / 30)', () {
      expect(estimatedOneRepMax(const SetLog(60, 10)), 80);
    });
    test('one rep is the weight itself', () {
      expect(estimatedOneRepMax(const SetLog(100, 1)), closeTo(103.33, 0.01));
    });
  });
}
