import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/compare.dart';
import 'package:tracker/logic/format.dart';
import 'package:tracker/logic/suggestion.dart';

List<SetLog> sets(List<(num, int)> s) => [
  for (final (kg, reps) in s) SetLog(kg.toDouble(), reps),
];

CompareExercise ex(
  int id,
  String name,
  List<(num, int)> s, {
  bool bodyweight = false,
}) => (id: id, name: name, bodyweight: bodyweight, sets: sets(s));

CompareSession session(
  int id,
  DateTime start,
  List<CompareExercise> exercises,
) => (
  id: id,
  name: 'Push Day',
  start: start,
  finished: true,
  exercises: exercises,
);

String row(List<CompareRow> rows, String label) {
  final r = rows.singleWhere((r) => r.label == label);
  return '${r.before} → ${r.after} | ${r.change.text}';
}

Direction dir(List<CompareRow> rows, String label) =>
    rows.singleWhere((r) => r.label == label).change.direction;

void main() {
  final d21 = DateTime(2026, 12, 21, 12);
  final d24 = DateTime(2026, 12, 24, 13);

  // The user's own incline dumbbell press on 21 and 24 Dec.
  final incline21 = ex(4, 'Incline dumbbell press', [
    (12.5, 10),
    (15, 7),
    (15, 7),
  ]);
  final incline24 = ex(4, 'Incline dumbbell press', [
    (12.5, 10),
    (15, 10),
    (15, 10),
    (15, 8),
  ]);

  group('one exercise', () {
    test('sets, reps, volume and best set of a real pair', () {
      final c = compareExercises(incline21, incline24);
      expect(c.sameExercise, isTrue);
      expect(row(c.rows, 'Sets'), '3 → 4 | +1');
      expect(row(c.rows, 'Reps'), '24 → 38 | +14');
      expect(row(c.rows, 'Volume'), '335 → 545 kg | +210 kg (+63%)');
      expect(row(c.rows, 'Best set'), '15 × 7 → 15 × 10 | +3 reps');
      expect(c.rows.map((r) => r.change.direction).toSet(), {Direction.up});
    });

    test('sets pair by position and an extra set is added', () {
      final c = compareExercises(incline21, incline24);
      expect(
        [for (final p in c.sets) '${p.before} → ${p.after} | ${p.change.text}'],
        [
          '12.5 × 10 → 12.5 × 10 | same',
          '15 × 7 → 15 × 10 | +3 reps',
          '15 × 7 → 15 × 10 | +3 reps',
          'null → 15 × 8 | added',
        ],
      );
      expect(c.sets.map((p) => p.number), [1, 2, 3, 4]);
      expect(c.sets.last.change.direction, Direction.up);
    });

    test('a set that is gone is missing, and fewer is down', () {
      final c = compareExercises(incline24, incline21);
      expect(c.sets.last.after, isNull);
      expect(c.sets.last.change, (direction: Direction.down, text: 'missing'));
      expect(row(c.rows, 'Sets'), '4 → 3 | −1');
      expect(row(c.rows, 'Volume'), '545 → 335 kg | −210 kg (−39%)');
      expect(c.rows.map((r) => r.change.direction).toSet(), {Direction.down});
    });

    test('no change at all reads same everywhere', () {
      final c = compareExercises(incline21, incline21);
      for (final r in c.rows) {
        expect(r.change, (direction: Direction.same, text: 'same'));
      }
      for (final p in c.sets) {
        expect(p.change, (direction: Direction.same, text: 'same'));
      }
    });

    test('each row stands alone: heavier but fewer reps', () {
      final c = compareExercises(
        ex(1, 'Bench', [(15, 10)]),
        ex(1, 'Bench', [(17.5, 8)]),
      );
      expect(row(c.rows, 'Best set'), '15 × 10 → 17.5 × 8 | +2.5 kg, −2 reps');
      expect(dir(c.rows, 'Best set'), Direction.up);
      expect(dir(c.rows, 'Reps'), Direction.down);
      expect(row(c.rows, 'Volume'), '150 → 140 kg | −10 kg (−7%)');
    });

    test('lighter with more reps: the weight decides', () {
      expect(setChange(const SetLog(20, 5), const SetLog(17.5, 12)), (
        direction: Direction.down,
        text: '−2.5 kg, +7 reps',
      ));
    });

    test('one rep is singular and weights carry no rounding noise', () {
      expect(
        setChange(const SetLog(10, 8), const SetLog(10, 7)).text,
        '−1 rep',
      );
      expect(
        setChange(const SetLog(0.1, 8), const SetLog(0.3, 8)).text,
        '+0.2 kg',
      );
    });

    test('best set is the heaviest, then the most reps', () {
      final c = compareExercises(
        ex(1, 'Fly', [(30, 8), (30, 10), (25, 20)]),
        ex(1, 'Fly', [(35, 3), (30, 15)]),
      );
      expect(row(c.rows, 'Best set'), '30 × 10 → 35 × 3 | +5 kg, −7 reps');
    });

    test('no percentage when there was no volume before', () {
      final c = compareExercises(
        ex(1, 'Dips', [(0, 8)], bodyweight: true),
        ex(1, 'Dips', [(10, 8)], bodyweight: true),
      );
      expect(row(c.rows, 'Volume'), '0 → 80 kg | +80 kg');
      expect(row(c.rows, 'Best set'), 'BW × 8 → +10 × 8 | +10 kg');
    });

    test('volume dropping to nothing is −100%', () {
      final c = compareExercises(
        ex(1, 'Dips', [(10, 8)], bodyweight: true),
        ex(1, 'Dips', [(0, 8)], bodyweight: true),
      );
      expect(row(c.rows, 'Volume'), '80 → 0 kg | −80 kg (−100%)');
    });

    test('a change too small for a percent shows none', () {
      final c = compareExercises(
        ex(1, 'Squat', [(100, 10), (100, 10)]),
        ex(1, 'Squat', [(100, 10), (100.1, 10)]),
      );
      expect(row(c.rows, 'Volume'), '2,000 → 2,001 kg | +1 kg');
    });

    test('volume keeps its decimals, so the change adds up', () {
      final c = compareExercises(
        ex(1, 'Curl', [(12.5, 7)]),
        ex(1, 'Curl', [(12.5, 8)]),
      );
      expect(row(c.rows, 'Volume'), '87.5 → 100 kg | +12.5 kg (+14%)');
    });

    test('bodyweight without added weight has no volume row', () {
      final c = compareExercises(
        ex(31, 'Pull-ups', [(0, 8), (0, 6)], bodyweight: true),
        ex(31, 'Pull-ups', [(0, 8), (0, 8)], bodyweight: true),
      );
      expect(c.rows.map((r) => r.label), ['Sets', 'Reps', 'Best set']);
      expect(row(c.rows, 'Reps'), '14 → 16 | +2');
    });
  });

  group('two different exercises', () {
    test('differences are shown but never as good or bad', () {
      final c = compareExercises(
        ex(36, 'Smith machine row', [(60, 10), (65, 8), (70, 8)]),
        ex(34, 'Barbell bent-over row', [(25, 11), (30, 10)]),
      );
      expect(c.sameExercise, isFalse);
      expect(row(c.rows, 'Reps'), '26 → 21 | −5');
      expect(c.sets.last.change.text, 'missing');
      expect(
        {
          for (final r in c.rows) r.change.direction,
          for (final p in c.sets) p.change.direction,
        },
        {Direction.neutral},
      );
    });

    test('the same name with another id is a different exercise', () {
      final c = compareExercises(
        ex(1, 'Curl', [(10, 8)]),
        ex(2, 'Curl', [(10, 9)]),
      );
      expect(c.sameExercise, isFalse);
    });

    test('bodyweight against weighted compares only sets and reps', () {
      final c = compareExercises(
        ex(31, 'Pull-ups', [(0, 8), (0, 6)], bodyweight: true),
        ex(33, 'Lat pulldown', [(35, 12), (40, 8), (40, 6)]),
      );
      expect(row(c.rows, 'Sets'), '2 → 3 | +1');
      expect(row(c.rows, 'Reps'), '14 → 26 | +12');
      expect(row(c.rows, 'Volume'), '0 → 980 kg | –');
      expect(row(c.rows, 'Best set'), 'BW × 8 → 40 × 8 | –');
      expect(c.sets.map((p) => p.change.text), ['–', '–', 'added']);
    });
  });

  group('two workouts', () {
    final crossover = ex(9, 'Cable crossover', [(10, 10), (10, 10), (10, 10)]);
    final face = ex(46, 'Face pull', [(20, 12)]);
    final pec21 = ex(10, 'Pec deck fly', [(25, 10), (30, 10), (30, 8)]);
    final pec24 = ex(10, 'Pec deck fly', [(25, 10), (35, 10)]);
    final a = session(1, d21, [pec21, incline21, crossover]);
    final b = session(4, d24, [incline24, face, pec24]);

    test('totals count every exercise, shared or not', () {
      final c = compareWorkouts(a, b);
      expect(row(c.totals, 'Sets'), '9 → 7 | −2');
      expect(row(c.totals, 'Reps'), '82 → 70 | −12');
      expect(
        row(c.totals, 'Volume'),
        '1,425 → 1,385 kg | −40 kg (−3%)',
      );
    });

    test('same exercises follow the newer order; the rest is listed', () {
      final c = compareWorkouts(a, b);
      expect(c.same.map((e) => e.newer.name), [
        'Incline dumbbell press',
        'Pec deck fly',
      ]);
      expect(c.same.every((e) => e.sameExercise), isTrue);
      expect(c.onlyOlder.map((e) => e.name), ['Cable crossover']);
      expect(c.onlyNewer.map((e) => e.name), ['Face pull']);
    });

    test('the order they are given in does not matter', () {
      final one = compareWorkouts(a, b);
      final two = compareWorkouts(b, a);
      expect(one.older.id, 1);
      expect(two.older.id, 1);
      expect(two.newer.id, 4);
      expect(two.totals, one.totals);
      expect(two.onlyOlder, one.onlyOlder);
      expect(two.onlyNewer, one.onlyNewer);
    });

    test('with the same start time the lower id is the older', () {
      final x = session(8, d21, [pec21]);
      final y = session(7, d21, [pec21]);
      expect(compareWorkouts(x, y).older.id, 7);
      expect(compareWorkouts(y, x).older.id, 7);
    });

    test('nothing in common still has totals', () {
      final c = compareWorkouts(
        session(1, d21, [crossover]),
        session(2, d24, [face]),
      );
      expect(c.same, isEmpty);
      expect(row(c.totals, 'Sets'), '3 → 1 | −2');
      expect(c.onlyOlder, [crossover]);
      expect(c.onlyNewer, [face]);
    });

    test('a session without sets cannot be compared', () {
      expect(canCompare(a), isTrue);
      expect(canCompare(session(9, d21, [])), isFalse);
      expect(canCompare(session(9, d21, [ex(1, 'Fly', [])])), isFalse);
    });
  });

  group('picker', () {
    final smithRow = ex(36, 'Smith machine row', [(60, 10)]);
    final pulldown = ex(33, 'Lat pulldown', [(35, 12)]);
    final bentRow = ex(34, 'Barbell bent-over row', [(25, 11)]);
    final hammer = ex(51, 'Hammer curl', [(12.5, 10)]);

    test('nothing chosen: workout order, no groups', () {
      final o = pickOptions(null, [pulldown, bentRow, hammer]);
      expect(o.map((x) => x.exercise), [pulldown, bentRow, hammer]);
      expect(o.every((x) => x.group == null), isTrue);
    });

    test('same first, then similar, then others; none left out', () {
      final o = pickOptions(smithRow, [pulldown, bentRow, hammer, smithRow]);
      expect(o, [
        (group: PickGroup.same, exercise: smithRow),
        (group: PickGroup.similar, exercise: bentRow),
        (group: PickGroup.other, exercise: pulldown),
        (group: PickGroup.other, exercise: hammer),
      ]);
    });
  });

  group('dates', () {
    final now = DateTime(2026, 12, 27);
    test('plain this year, with the year otherwise', () {
      final old = session(1, DateTime(2025, 12, 22, 9), []);
      final recent = session(2, d24, []);
      expect(sessionDate(recent, old, now), 'Thu 24 Dec');
      expect(sessionDate(old, recent, now), 'Mon 22 Dec 2025');
    });

    test('two sessions on one day show their time', () {
      final am = session(1, DateTime(2026, 12, 24, 9, 5), []);
      final pm = session(2, DateTime(2026, 12, 24, 18, 30), []);
      expect(sessionDate(am, pm, now), 'Thu 24 Dec, 09:05');
      expect(sessionDate(pm, am, now), 'Thu 24 Dec, 18:30');
    });
  });

  group('number text', () {
    test('fmtSigned has a sign, commas and no stray comma', () {
      expect(fmtSigned(-123), '−123');
      expect(fmtSigned(-1234.5), '−1,234.5');
      expect(fmtSigned(1160), '+1,160');
      expect(fmtSigned(0), '0');
    });

    test('fmtAmount shows decimals only when there are any', () {
      expect(fmtAmount(0), '0');
      expect(fmtAmount(2070), '2,070');
      expect(fmtAmount(1234.56), '1,234.56');
    });
  });
}
