import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/lifts_up.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/logic/suggestion.dart';

/// Sessions one week apart, each a list of (kg, reps), oldest first.
List<SessionSets> sessions(List<List<(double, int)>> all) => [
  for (final (i, sets) in all.indexed)
    (
      date: DateTime(2026, 12, 1 + 7 * i),
      sets: [for (final (kg, reps) in sets) SetLog(kg, reps)],
    ),
];

LiftHistory lift(
  int id,
  List<List<(double, int)>> all, {
  bool bodyweight = false,
}) => (id: id, bodyweight: bodyweight, sessions: sessions(all));

void main() {
  test('no lifts, one session and no sessions give nothing', () {
    expect(liftsUp([]), isEmpty);
    expect(
      liftsUp([
        lift(1, [
          [(50, 8)],
        ]),
        lift(2, []),
      ]),
      isEmpty,
    );
  });

  test('more reps at the same weight', () {
    final up = liftsUp([
      lift(1, [
        [(15, 7), (15, 7)],
        [(15, 10), (15, 8)],
      ]),
    ]).single;
    expect(up.id, 1);
    expect((up.before.weightKg, up.before.reps), (15, 7));
    expect((up.after.weightKg, up.after.reps), (15, 10));
    expect(up.change, '+3 reps');
  });

  test('more weight counts, whatever the reps', () {
    final up = liftsUp([
      lift(1, [
        [(30, 10)],
        [(35, 6)],
      ]),
    ]).single;
    expect(up.change, '+5 kg');
  });

  test('same or less is not up', () {
    expect(
      liftsUp([
        lift(1, [
          [(50, 8)],
          [(50, 8)],
        ]),
        lift(2, [
          [(50, 9)],
          [(50, 8)],
        ]),
        lift(3, [
          [(50, 8)],
          [(47.5, 12)],
        ]),
      ]),
      isEmpty,
    );
  });

  test('only the first and the last session are compared', () {
    final up = liftsUp([
      lift(1, [
        [(50, 8)],
        [(70, 8)],
        [(52.5, 8)],
      ]),
    ]).single;
    expect(up.change, '+2.5 kg');
  });

  test('largest estimated 1RM gain in percent first, not in kg', () {
    final ups = liftsUp([
      lift(1, [
        [(100, 8)],
        [(105, 8)], // +5 %
      ]),
      lift(2, [
        [(10, 8)],
        [(12.5, 8)], // +25 %
      ]),
      lift(3, [
        [(20, 10)],
        [(22.5, 10)], // +12.5 %
      ]),
    ]);
    expect([for (final u in ups) u.id], [2, 3, 1]);
  });

  test('bodyweight lifts come last, by reps gained', () {
    final ups = liftsUp([
      lift(1, [
        [(0, 5)],
        [(0, 7)],
      ], bodyweight: true),
      lift(2, [
        [(0, 5)],
        [(0, 10)],
      ], bodyweight: true),
      lift(3, [
        [(100, 8)],
        [(102.5, 8)],
      ]),
    ]);
    expect([for (final u in ups) u.id], [3, 2, 1]);
  });

  test('a gain from 0 kg comes before any percentage', () {
    final ups = liftsUp([
      lift(1, [
        [(10, 8)],
        [(20, 8)],
      ]),
      lift(2, [
        [(0, 8)],
        [(5, 8)],
      ]),
    ]);
    expect([for (final u in ups) u.id], [2, 1]);
  });

  test('equal gains keep the given order', () {
    final same = [
      [(50.0, 8)],
      [(55.0, 8)],
    ];
    final ups = liftsUp([for (var i = 0; i < 40; i++) lift(i, same)]);
    expect([for (final u in ups) u.id], [for (var i = 0; i < 40; i++) i]);
  });
}
