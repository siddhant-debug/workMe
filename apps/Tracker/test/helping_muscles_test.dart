import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/logic/helping_muscles.dart';

void main() {
  const triceps = [
    Muscle.tricepsLong,
    Muscle.tricepsLateral,
    Muscle.tricepsMedial,
  ];

  const expected = <Muscle, List<Muscle>>{
    Muscle.upperChest: [Muscle.lowerChest, Muscle.frontDelt, ...triceps],
    Muscle.lowerChest: [Muscle.frontDelt, ...triceps],
    Muscle.frontDelt: [Muscle.upperChest, ...triceps],
    Muscle.sideDelt: [Muscle.traps],
    Muscle.rearDelt: [Muscle.traps, Muscle.midBack],
    Muscle.bicepsLong: [Muscle.bicepsShort, Muscle.brachialis, Muscle.forearms],
    Muscle.bicepsShort: [Muscle.bicepsLong, Muscle.brachialis, Muscle.forearms],
    Muscle.brachialis: [Muscle.bicepsLong, Muscle.forearms],
    Muscle.forearms: [],
    Muscle.tricepsLong: [Muscle.tricepsLateral, Muscle.tricepsMedial],
    Muscle.tricepsLateral: [Muscle.tricepsLong, Muscle.tricepsMedial],
    Muscle.tricepsMedial: [Muscle.tricepsLong, Muscle.tricepsLateral],
    Muscle.traps: [Muscle.forearms],
    Muscle.lats: [
      Muscle.rearDelt,
      Muscle.bicepsLong,
      Muscle.bicepsShort,
      Muscle.midBack,
    ],
    Muscle.midBack: [
      Muscle.rearDelt,
      Muscle.bicepsLong,
      Muscle.bicepsShort,
      Muscle.traps,
    ],
    Muscle.lowerBack: [
      Muscle.glutes,
      Muscle.hamstringsOuter,
      Muscle.hamstringsInner,
    ],
    Muscle.abs: [Muscle.obliques],
    Muscle.obliques: [Muscle.abs],
    Muscle.quadsCentre: [Muscle.glutes],
    Muscle.quadsOuter: [Muscle.glutes],
    Muscle.quadsInner: [Muscle.glutes],
    Muscle.adductors: [],
    Muscle.glutes: [Muscle.hamstringsOuter, Muscle.hamstringsInner],
    Muscle.hamstringsOuter: [Muscle.glutes, Muscle.calves],
    Muscle.hamstringsInner: [Muscle.glutes, Muscle.calves],
    Muscle.calves: [],
  };

  test('every muscle has its usual helpers', () {
    expect(expected.keys.toSet(), Muscle.values.toSet());
    for (final m in Muscle.values) {
      expect(suggestedHelping([m]), expected[m], reason: m.name);
    }
  });

  test('several main muscles combine, without the main ones', () {
    expect(suggestedHelping([Muscle.upperChest, Muscle.lowerChest]), [
      Muscle.frontDelt,
      ...triceps,
    ]);
    expect(suggestedHelping(triceps), isEmpty);
    expect(suggestedHelping([]), isEmpty);
  });
}
