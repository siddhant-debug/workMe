import '../data/muscles.dart';

/// The muscles that usually help when one is the main muscle, taken from the
/// built-in exercises. Filled in on "Your own exercise".
const _helpers = <Muscle, List<Muscle>>{
  Muscle.upperChest: [Muscle.lowerChest, Muscle.frontDelt, ..._triceps],
  Muscle.lowerChest: [Muscle.frontDelt, ..._triceps],
  Muscle.frontDelt: [Muscle.upperChest, ..._triceps],
  Muscle.sideDelt: [Muscle.traps],
  Muscle.rearDelt: [Muscle.midBack, Muscle.traps],
  Muscle.bicepsLong: [Muscle.bicepsShort, Muscle.brachialis, Muscle.forearms],
  Muscle.bicepsShort: [Muscle.bicepsLong, Muscle.brachialis, Muscle.forearms],
  Muscle.brachialis: [Muscle.bicepsLong, Muscle.forearms],
  Muscle.tricepsLong: _triceps,
  Muscle.tricepsLateral: _triceps,
  Muscle.tricepsMedial: _triceps,
  Muscle.traps: [Muscle.forearms],
  Muscle.lats: [..._biceps, Muscle.midBack, Muscle.rearDelt],
  Muscle.midBack: [Muscle.rearDelt, Muscle.traps, ..._biceps],
  Muscle.lowerBack: [Muscle.glutes, ..._hams],
  Muscle.abs: [Muscle.obliques],
  Muscle.obliques: [Muscle.abs],
  Muscle.quadsCentre: [Muscle.glutes],
  Muscle.quadsOuter: [Muscle.glutes],
  Muscle.quadsInner: [Muscle.glutes],
  Muscle.glutes: _hams,
  Muscle.hamstringsOuter: [Muscle.glutes, Muscle.calves],
  Muscle.hamstringsInner: [Muscle.glutes, Muscle.calves],
};

const _triceps = [
  Muscle.tricepsLong,
  Muscle.tricepsLateral,
  Muscle.tricepsMedial,
];
const _biceps = [Muscle.bicepsLong, Muscle.bicepsShort];
const _hams = [Muscle.hamstringsOuter, Muscle.hamstringsInner];

/// The helpers of all of [main] together, without [main] itself, in the order
/// of [Muscle.values].
List<Muscle> suggestedHelping(List<Muscle> main) {
  final found = {for (final m in main) ...?_helpers[m]}..removeAll(main);
  return [
    for (final m in Muscle.values)
      if (found.contains(m)) m,
  ];
}
