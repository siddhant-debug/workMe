import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/compare_view.dart';
import 'package:tracker/logic/suggestion.dart';

/// A December 2026 session. The 21st and the 28th are Mondays.
CompareSession session(
  int day,
  String name, {
  double kg = 10,
  int reps = 10,
  int sets = 1,
}) => (
  id: day,
  name: name,
  start: DateTime(2026, 12, day, 9),
  finished: true,
  exercises: [
    (
      id: 1,
      name: 'Curl',
      bodyweight: false,
      sets: [for (var i = 0; i < sets; i++) SetLog(kg, reps)],
    ),
  ],
);

void main() {
  group('setsRepsLine', () {
    String line(CompareSession a, CompareSession b) => setsRepsLine(a, b);

    test('both fewer at heavier weights', () {
      expect(
        line(
          session(1, 'A', sets: 3, reps: 10, kg: 10),
          session(2, 'A', sets: 2, reps: 12, kg: 20),
        ),
        '1 set and 6 reps fewer, at heavier weights',
      );
    });

    test('more reps at lighter weights', () {
      expect(
        line(
          session(1, 'A', reps: 8, kg: 100),
          session(2, 'A', reps: 9, kg: 50),
        ),
        '1 rep more, at lighter weights',
      );
    });

    test('the two going different ways', () {
      expect(
        line(
          session(1, 'A', sets: 3, reps: 5),
          session(2, 'A', sets: 2, reps: 12),
        ),
        '1 set fewer, 9 reps more',
      );
    });

    test('no weight is named when none changed', () {
      CompareSession two(int curlReps, int squatReps) => (
        id: curlReps,
        name: 'A',
        start: DateTime(2026, 12, 1),
        finished: true,
        exercises: [
          (id: 1, name: 'Curl', bodyweight: false, sets: [SetLog(10, curlReps)]),
          (
            id: 2,
            name: 'Squat',
            bodyweight: false,
            sets: [SetLog(100, squatReps)],
          ),
        ],
      );
      // Volume 700 to 900 kg with 7 reps fewer.
      expect(line(two(20, 5), two(10, 8)), '7 reps fewer');
    });

    test('nothing changed', () {
      expect(line(session(1, 'A'), session(2, 'A')), 'Same sets and reps');
    });
  });

  group('sessionsLine', () {
    test('equal and different counts', () {
      expect(sessionsLine(3, 3, 'last week'), '3 sessions in both weeks');
      expect(sessionsLine(1, 1, 'last week'), '1 session in both weeks');
      expect(sessionsLine(4, 3, 'last week'), '4 sessions, 3 last week');
    });
  });

  group('weekdayRange', () {
    test('Monday alone, and Monday to a later day', () {
      expect(weekdayRange(1), 'Monday');
      expect(weekdayRange(3), 'Monday to Wednesday');
    });
  });

  group('weekSides', () {
    final now = DateTime(2026, 12, 30, 18); // a Wednesday
    final all = [
      session(21, 'Push', kg: 10), // last Monday
      session(24, 'Pull', kg: 20), // last Thursday
      session(25, 'Legs', kg: 30), // last Friday
      session(28, 'Push', kg: 15),
      session(29, 'Pull', kg: 25),
    ];

    test('against this week, both stop at today', () {
      final w = weekSides(all, DateTime(2026, 12, 21), DateTime(2026, 12, 28), now);
      expect(w.sameDays, isTrue);
      expect(w.sessions.map((s) => s.id), [21, 28, 29]);
      // Pull was done later last week, so it has no figure up to today.
      expect(w.plans, [
        (name: 'Push', olderKg: 100.0, newerKg: 150.0, later: false),
        (name: 'Pull', olderKg: null, newerKg: 250.0, later: true),
      ]);
      // Still to come counts the whole earlier week.
      expect(w.toCome, [(name: 'Legs', kg: 300.0)]);
    });

    test('a session without a plan is never still to come', () {
      final w = weekSides(
        all,
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 28),
        now,
        noPlan: {25},
      );
      expect(w.toCome, isEmpty);
    });

    test('two past weeks compare in full', () {
      final w = weekSides(
        all,
        DateTime(2026, 12, 21),
        DateTime(2026, 12, 28),
        DateTime(2027, 1, 6),
      );
      expect(w.sameDays, isFalse);
      expect(w.sessions.length, 5);
      expect(w.toCome, isEmpty);
      expect(w.plans.last, (
        name: 'Legs',
        olderKg: 300.0,
        newerKg: null,
        later: false,
      ));
    });
  });

  group('default pairs', () {
    test('this week and last week, when both have sets', () {
      final now = DateTime(2026, 12, 30);
      expect(defaultWeeks([session(21, 'A'), session(28, 'A')], now), (
        older: DateTime(2026, 12, 21),
        newer: DateTime(2026, 12, 28),
      ));
      expect(defaultWeeks([session(28, 'A')], now), isNull);
      expect(defaultWeeks([session(21, 'A')], now), isNull);
    });

    test('last week needs sets by today\'s weekday', () {
      // Monday the 28th; last week trained on Thursday only.
      final now = DateTime(2026, 12, 28);
      expect(
        defaultWeeks([session(24, 'A'), session(28, 'A')], now),
        isNull,
      );
    });

    test('the latest workout and the one before on its plan', () {
      final pair = latestPair([
        (planId: 1, session: session(21, 'A')),
        (planId: 2, session: session(22, 'B')),
        (planId: 1, session: session(28, 'A')),
      ]);
      expect((pair!.older.id, pair.newer.id), (21, 28));
    });

    test('none when the latest has no earlier one on its plan', () {
      expect(
        latestPair([
          (planId: 1, session: session(21, 'A')),
          (planId: 2, session: session(22, 'B')),
        ]),
        isNull,
      );
      expect(
        latestPair([
          (planId: null, session: session(21, 'Workout')),
          (planId: null, session: session(22, 'Workout')),
        ]),
        isNull,
      );
    });
  });
}
