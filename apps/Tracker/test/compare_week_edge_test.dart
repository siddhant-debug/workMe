// The edges of a week taken as one session: its first and last moment, a new
// year, a clock change, weeks with nothing in them and plans done twice.
//
// The clock-change dates mean something only where there is daylight saving
// time: also run with TZ=Europe/London or TZ=America/New_York.
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/week_total.dart';

CompareExercise ex(int id, List<(double, int)> s, {bool bodyweight = false}) =>
    (
      id: id,
      name: 'Exercise $id',
      bodyweight: bodyweight,
      sets: [for (final (kg, reps) in s) SetLog(kg, reps)],
    );

CompareSession session(
  int id,
  String plan,
  DateTime start, [
  List<CompareExercise>? exercises,
]) => (
  id: id,
  name: plan,
  start: start,
  finished: true,
  exercises:
      exercises ??
      [
        ex(id, [(10, id)]),
      ],
);

List<int> idsIn(List<CompareSession> all, DateTime day) => [
  for (final e in weekSession(all, day).exercises) e.id,
];

List<int> repsOf(CompareExercise e) => [for (final s in e.sets) s.reps];

void main() {
  group('the edges of a week', () {
    final all = [
      session(1, 'Push', DateTime(2026, 12, 20, 23, 59, 59, 999)),
      session(2, 'Push', DateTime(2026, 12, 21)),
      session(3, 'Push', DateTime(2026, 12, 27, 23, 59, 59, 999)),
      session(4, 'Push', DateTime(2026, 12, 28)),
    ];

    test('the first and the last moment belong to it', () {
      expect(idsIn(all, DateTime(2026, 12, 21)), [2, 3]);
      expect(idsIn(all, DateTime(2026, 12, 27, 23, 59, 59, 999)), [2, 3]);
    });

    test('plan totals split at the same moments', () {
      expect(planTotals(all, DateTime(2026, 12, 27), DateTime(2026, 12, 14)), [
        (name: 'Push', olderKg: 10.0, newerKg: 50.0),
      ]);
    });

    test('a week over the new year is one week', () {
      final turn = [
        session(1, 'Push', DateTime(2026, 12, 27, 18)),
        session(2, 'Push', DateTime(2026, 12, 31, 18)),
        session(3, 'Push', DateTime(2027, 1, 3, 18)),
        session(4, 'Push', DateTime(2027, 1, 4, 18)),
      ];
      final w = weekSession(turn, DateTime(2027, 1, 1));
      expect(w.start, DateTime(2026, 12, 28));
      expect(w.exercises.map((e) => e.id), [2, 3]);
    });

    test('across the new year, the older week is still the older side', () {
      final turn = [
        session(1, 'Push', DateTime(2026, 12, 22)),
        session(2, 'Push', DateTime(2027, 1, 5)),
      ];
      const want = [(name: 'Push', olderKg: 10.0, newerKg: 20.0)];
      expect(
        planTotals(turn, DateTime(2027, 1, 5), DateTime(2026, 12, 22)),
        want,
      );
      final c = compareWorkouts(
        weekSession(turn, DateTime(2027, 1, 5)),
        weekSession(turn, DateTime(2026, 12, 22)),
      );
      expect(c.older.start, DateTime(2026, 12, 21));
      expect(c.newer.start, DateTime(2027, 1, 4));
    });

    // Europe and North America, spring and autumn 2027: each a Sunday.
    for (final (month, day) in [(3, 14), (3, 28), (10, 31), (11, 7)]) {
      test('a clock change on $day/$month/2027 moves nothing', () {
        final change = [
          session(1, 'Push', DateTime(2027, month, day - 7, 23, 59)),
          session(2, 'Push', DateTime(2027, month, day - 6)),
          session(3, 'Push', DateTime(2027, month, day, 23, 59)),
          session(4, 'Push', DateTime(2027, month, day + 1)),
        ];
        final w = weekSession(change, DateTime(2027, month, day, 12));
        expect(w.start, DateTime(2027, month, day - 6));
        expect(w.exercises.map((e) => e.id), [2, 3]);
        expect(
          weekSession(change, DateTime(2027, month, day + 1)).start,
          (DateTime(2027, month, day + 1)),
        );
      });
    }
  });

  group('weeks with nothing in them', () {
    final one = [session(1, 'Push', DateTime(2026, 12, 22))];
    final empty = DateTime(2026, 12, 15);
    final other = DateTime(2026, 12, 8);

    test('two empty weeks give no plans', () {
      expect(planTotals(one, empty, other), isEmpty);
      expect(planTotals([], empty, other), isEmpty);
    });

    test('an empty older week leaves every exercise in the newer only', () {
      final c = compareWorkouts(
        weekSession(one, DateTime(2026, 12, 22)),
        weekSession(one, empty),
      );
      expect(c.older.exercises, isEmpty);
      expect(c.same, isEmpty);
      expect(c.onlyNewer.map((e) => e.id), [1]);
      expect(volumeSplit(c), (shared: 0, sharedKg: 0.0, otherKg: 10.0));
      expect(c.totals.first.change.text, '+1');
    });
  });

  group('bodyweight over a week', () {
    final all = [
      session(1, 'Pull', DateTime(2026, 12, 14), [
        ex(1, [(0, 8)], bodyweight: true),
      ]),
      session(2, 'Pull', DateTime(2026, 12, 21), [
        ex(1, [(0, 9)], bodyweight: true),
      ]),
      session(3, 'Pull', DateTime(2026, 12, 24), [
        ex(1, [(5, 6)], bodyweight: true),
      ]),
    ];

    test('sets with and without added weight merge in date order', () {
      final e = weekSession(all, DateTime(2026, 12, 21)).exercises.single;
      expect(e.bodyweight, isTrue);
      expect(repsOf(e), [9, 6]);
      expect([for (final s in e.sets) s.weightKg], [0, 5]);
    });

    test('two weeks without added weight have no volume line', () {
      final c = compareWorkouts(
        weekSession(all.sublist(0, 1), DateTime(2026, 12, 14)),
        weekSession(all.sublist(1, 2), DateTime(2026, 12, 21)),
      );
      expect(c.totals.map((r) => r.label), ['Sets', 'Reps']);
    });

    test('added weight counts in the plan total', () {
      expect(planTotals(all, DateTime(2026, 12, 14), DateTime(2026, 12, 21)), [
        (name: 'Pull', olderKg: 0.0, newerKg: 30.0),
      ]);
    });
  });

  group('the same plan twice in a week', () {
    final all = [
      session(4, 'Push', DateTime(2026, 12, 25), [
        ex(1, [(60, 4)]),
      ]),
      session(3, 'Legs', DateTime(2026, 12, 23), [
        ex(2, [(100, 3)]),
      ]),
      session(2, 'Push', DateTime(2026, 12, 21), [
        ex(1, [(50, 5)]),
      ]),
    ];
    final day = DateTime(2026, 12, 21);
    final before = DateTime(2026, 12, 14);

    test('is one row, placed where it was first done', () {
      expect(planTotals(all, before, day), [
        (name: 'Push', olderKg: null, newerKg: 490.0),
        (name: 'Legs', olderKg: null, newerKg: 300.0),
      ]);
    });

    test('the plan totals add up to the week card total', () {
      final rows = planTotals(all, before, day);
      final card = weekTotal([
        for (final s in all)
          (start: s.start, sets: [for (final e in s.exercises) ...e.sets]),
      ], day);
      expect(rows.fold(0.0, (sum, r) => sum + r.newerKg!), card.volumeKg);
    });

    test('two workouts at the same moment merge by id', () {
      final w = weekSession([
        session(9, 'Push', day, [
          ex(1, [(1, 2)]),
        ]),
        session(8, 'Push', day, [
          ex(1, [(1, 1)]),
        ]),
      ], day);
      expect(repsOf(w.exercises.single), [1, 2]);
    });
  });
}
