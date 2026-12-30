// A week taken as one session, and each plan's kg in two weeks.
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/suggestion.dart';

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
  DateTime start,
  List<CompareExercise> exercises, {
  bool finished = true,
}) => (
  id: id,
  name: plan,
  start: start,
  finished: finished,
  exercises: exercises,
);

List<String> sets(CompareExercise e) => [
  for (final s in e.sets) '${s.weightKg} × ${s.reps}',
];

void main() {
  // Weeks of Mon 14 and Mon 21 Dec 2026.
  final sun20 = DateTime(2026, 12, 20, 23, 59);
  final mon21 = DateTime(2026, 12, 21);
  final thu24 = DateTime(2026, 12, 24, 13);
  final sun27 = DateTime(2026, 12, 27, 23, 59);
  final mon28 = DateTime(2026, 12, 28);
  final tue15 = DateTime(2026, 12, 15, 9);

  group('a week as one session', () {
    test('Monday to Sunday, and nothing from the weeks around it', () {
      final w = weekSession([
        session(1, 'Push', sun20, [
          ex(1, [(1, 1)]),
        ]),
        session(2, 'Push', mon21, [
          ex(2, [(2, 2)]),
        ]),
        session(3, 'Push', sun27, [
          ex(3, [(3, 3)]),
        ]),
        session(4, 'Push', mon28, [
          ex(4, [(4, 4)]),
        ]),
      ], thu24);
      expect(w.exercises.map((e) => e.id), [2, 3]);
      expect(w.start, mon21);
      expect(w.finished, isTrue);
    });

    test('the sets of an exercise are merged in date order', () {
      // Given newest first, as History has them.
      final w = weekSession([
        session(2, 'Pull', thu24, [
          ex(7, [(30, 8)]),
          ex(1, [(55, 6), (55, 5)]),
        ]),
        session(1, 'Push', mon21, [
          ex(1, [(50, 10), (50, 9)]),
          ex(2, [(20, 12)]),
        ]),
      ], mon21);
      expect(w.exercises.map((e) => e.id), [1, 2, 7]);
      expect(w.exercises.first.name, 'Exercise 1');
      expect(sets(w.exercises.first), [
        '50.0 × 10',
        '50.0 × 9',
        '55.0 × 6',
        '55.0 × 5',
      ]);
    });

    test('the sessions given are left as they were', () {
      final first = session(1, 'Push', mon21, [
        ex(1, [(50, 10)]),
      ]);
      weekSession([
        first,
        session(2, 'Push', thu24, [
          ex(1, [(55, 10)]),
        ]),
      ], mon21);
      expect(first.exercises.single.sets.length, 1);
    });

    test('bodyweight stays bodyweight', () {
      final w = weekSession([
        session(1, 'Pull', mon21, [
          ex(1, [(0, 8)], bodyweight: true),
        ]),
      ], mon21);
      expect(w.exercises.single.bodyweight, isTrue);
    });

    test('a workout still open leaves the week unfinished', () {
      final w = weekSession([
        session(1, 'Push', mon21, [
          ex(1, [(50, 10)]),
        ]),
        session(2, 'Pull', thu24, [
          ex(2, [(20, 10)]),
        ], finished: false),
      ], mon21);
      expect(w.finished, isFalse);
    });

    test('an empty week has nothing to compare', () {
      final w = weekSession([], thu24);
      expect(w.exercises, isEmpty);
      expect(w.start, mon21);
      expect(canCompare(w), isFalse);
    });

    test('two weeks compare like two workouts, the older week first', () {
      final all = [
        session(3, 'Push', thu24, [
          ex(1, [(55, 10)]),
        ]),
        session(2, 'Push', mon21, [
          ex(1, [(50, 10)]),
        ]),
        session(1, 'Push', tue15, [
          ex(1, [(50, 10)]),
          ex(2, [(20, 10)]),
        ]),
      ];
      final c = compareWorkouts(
        weekSession(all, mon21),
        weekSession(all, tue15),
      );
      expect(c.older.start, DateTime(2026, 12, 14));
      expect(c.same.single.newer.sets.length, 2);
      expect(c.onlyOlder.map((e) => e.id), [2]);
      expect(volumeSplit(c), (shared: 1, sharedKg: 550.0, otherKg: -200.0));
    });
  });

  group('kg by plan', () {
    final all = [
      session(5, 'Legs', thu24, [
        ex(5, [(100, 5)]),
      ]),
      session(4, 'Push', mon21.add(const Duration(days: 1)), [
        ex(1, [(0.1, 3)]),
      ]),
      session(3, 'Push', mon21, [
        ex(1, [(0.1, 3), (0.1, 3)]),
        ex(2, [(10, 10)]),
      ]),
      session(2, 'Pull', tue15.add(const Duration(days: 1)), [
        ex(3, [(40, 10)]),
      ]),
      session(1, 'Push', tue15, [
        ex(1, [(50, 10)]),
      ]),
      session(6, 'Arms', mon28, [
        ex(4, [(10, 10)]),
      ]),
    ];

    test('the newer week in its date order, then plans only in the older', () {
      expect(planTotals(all, tue15, thu24), [
        (name: 'Push', olderKg: 500.0, newerKg: 100.9),
        (name: 'Legs', olderKg: null, newerKg: 500.0),
        (name: 'Pull', olderKg: 400.0, newerKg: null),
      ]);
    });

    test('the order the weeks are given in does not matter', () {
      expect(planTotals(all, thu24, tue15), planTotals(all, tue15, thu24));
    });

    test('a plan without weight is 0, not missing', () {
      final bw = session(1, 'Core', mon21, [
        ex(1, [(0, 20)], bodyweight: true),
      ]);
      expect(planTotals([bw], tue15, mon21), [
        (name: 'Core', olderKg: null, newerKg: 0.0),
      ]);
    });

    test('a workout without sets does not count as doing the plan', () {
      expect(
        planTotals([session(1, 'Push', mon21, [])], tue15, mon21),
        isEmpty,
      );
    });
  });

  test('a count row reads like the other totals', () {
    final up = countRow('Sessions', 2, 3);
    expect((up.label, up.before, up.after), ('Sessions', '2', '3'));
    expect(up.change, (direction: Direction.up, text: '+1'));
    expect(countRow('Sessions', 3, 3).change.text, 'same');
    expect(countRow('Sessions', 3, 1).change, (
      direction: Direction.down,
      text: '−2',
    ));
  });
}
