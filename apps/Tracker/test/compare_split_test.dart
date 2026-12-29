// The kg change of two workouts, split into the exercises in both and the rest.
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/format.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';

CompareExercise ex(
  int id,
  List<(double, int)> s, {
  bool bodyweight = false,
}) => (
  id: id,
  name: 'Exercise $id',
  bodyweight: bodyweight,
  sets: [for (final (kg, reps) in s) SetLog(kg, reps)],
);

CompareSession session(int day, List<CompareExercise> exercises) => (
  id: day,
  name: 'Push Day',
  start: DateTime(2026, 12, day, 9),
  finished: true,
  exercises: exercises,
);

({int shared, double sharedKg, double? otherKg}) split(
  List<CompareExercise> older,
  List<CompareExercise> newer,
) => volumeSplit(compareWorkouts(session(21, older), session(24, newer)));

double total(List<CompareExercise> e) =>
    volumeKg([for (final x in e) ...x.sets]);

void main() {
  test('one shared exercise and nothing else has no rest', () {
    final s = split(
      [
        ex(1, [(50, 10)]),
      ],
      [
        ex(1, [(55, 10)]),
      ],
    );
    expect(s.shared, 1);
    expect(s.sharedKg, 50);
    expect(s.otherKg, isNull);
  });

  test('several shared, with other exercises on both sides', () {
    final s = split(
      [
        ex(1, [(50, 10)]),
        ex(2, [(20, 10)]),
        ex(3, [(100, 10)]),
      ],
      [
        ex(2, [(30, 10)]),
        ex(1, [(91, 10)]),
        ex(4, [(61.5, 10)]),
      ],
    );
    expect(s.shared, 2);
    expect(s.sharedKg, 510);
    expect(s.otherKg, -385);
  });

  test('nothing shared: nothing from shared exercises', () {
    final s = split(
      [
        ex(1, [(50, 10)]),
      ],
      [
        ex(2, [(60, 10)]),
      ],
    );
    expect(s.shared, 0);
    expect(s.sharedKg, 0);
    expect(s.otherKg, 100);
  });

  test('other exercises on one side only still give a rest', () {
    final onlyOlder = split(
      [
        ex(1, [(50, 10)]),
        ex(2, [(20, 10)]),
      ],
      [
        ex(1, [(50, 10)]),
      ],
    );
    expect((onlyOlder.sharedKg, onlyOlder.otherKg), (0, -200));

    final onlyNewer = split(
      [
        ex(1, [(50, 10)]),
      ],
      [
        ex(1, [(50, 10)]),
        ex(2, [(20, 10)]),
      ],
    );
    expect((onlyNewer.sharedKg, onlyNewer.otherKg), (0, 200));
  });

  test('other exercises without weight give a rest of 0, not none', () {
    final s = split(
      [
        ex(1, [(50, 10)]),
      ],
      [
        ex(1, [(50, 10)]),
        ex(2, [(0, 8)], bodyweight: true),
      ],
    );
    expect(s.otherKg, 0);
  });

  test('the two parts add up to the total with 2.5 kg steps', () {
    for (var step = 1; step <= 40; step++) {
      final older = [
        ex(1, [(2.5 * step, 7), (2.5 * step + 2.5, 9)]),
        ex(2, [(12.5, step)]),
      ];
      final newer = [
        ex(1, [(2.5 * step + 2.5, 11)]),
        ex(3, [(7.5, step + 1), (2.5 * step, 3)]),
      ];
      final s = split(older, newer);
      final kg = roundKg(total(newer) - total(older));
      expect(roundKg(s.sharedKg + s.otherKg!), kg, reason: 'step $step');
      expect(s.sharedKg, roundKg(total([newer[0]]) - total([older[0]])));
    }
  });

  test('the rest is the rounded total minus the rounded shared part', () {
    // Both parts have binary noise; what is shown still adds up.
    final s = split(
      [
        ex(1, [(0.1, 3)]),
        ex(2, [(0.7, 3)]),
      ],
      [
        ex(1, [(0.2, 3)]),
        ex(3, [(1.1, 3)]),
      ],
    );
    expect(s.sharedKg, 0.3);
    expect(s.otherKg, 1.2);
    expect(roundKg(s.sharedKg + s.otherKg!), 1.5);
  });
}
