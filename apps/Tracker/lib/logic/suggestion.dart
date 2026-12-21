const minReps = 8;
const topReps = 10;
const requiredSets = 3;
const weightStepKg = 2.5;

class SetLog {
  const SetLog(this.weightKg, this.reps);
  final double weightKg;
  final int reps;
}

class Target {
  const Target(this.weightKg, this.reps);
  final double weightKg;
  final int reps;
}

/// How much the weight goes up or down for one tap, by equipment: cable
/// stacks and machines go in 5 kg plates, everything else in 2.5 kg.
double stepForEquipment(String equipment) =>
    equipment == 'Cable' || equipment == 'Machine' ? 5 : weightStepKg;

/// Target for the next session of an exercise, from its last session.
/// Rule: 3 sets of 10 at the heaviest weight, then one [step] more (2.5 kg
/// unless the equipment says otherwise) and restart at 8. Otherwise keep the
/// weight and aim for 10.
Target? nextTarget(List<SetLog> lastSession, {double step = weightStepKg}) {
  if (lastSession.isEmpty) return null;
  final weight = lastSession
      .map((s) => s.weightKg)
      .reduce((a, b) => a > b ? a : b);
  final done = lastSession
      .where((s) => s.weightKg == weight && s.reps >= topReps)
      .length;
  if (done >= requiredSets) return Target(weight + step, minReps);
  return Target(weight, topReps);
}
