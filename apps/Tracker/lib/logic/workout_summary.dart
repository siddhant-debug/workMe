import 'format.dart';
import 'stats.dart';
import 'suggestion.dart';
import 'target_kind.dart';

/// One exercise of a workout: what was done last time, what was asked for and
/// what was done now.
typedef ExerciseWork = ({
  String name,
  List<SetLog> last,
  Target? target,
  List<SetLog> done,
});

/// An exercise whose best set improved.
typedef Gain = ({String name, SetLog before, SetLog after, String change});

typedef WorkoutSummary = ({
  List<ExerciseWork> toBeat,
  List<ExerciseWork> beaten,
  List<ExerciseWork> exercisesDone,
  List<ExerciseWork> baselines,
  List<Gain> gains,
});

WorkoutSummary summariseWorkout(List<ExerciseWork> exercises) {
  final toBeat = [
    for (final e in exercises)
      if (targetKind(e.last, e.target) == TargetKind.beat) e,
  ];
  final gains = <Gain>[];
  for (final e in exercises) {
    final before = bestSet(e.last);
    final after = bestSet(e.done);
    if (before == null || after == null) continue;
    final kg = roundKg(after.weightKg - before.weightKg);
    final reps = after.reps - before.reps;
    // The weight decides; reps only count at the same weight.
    if ((kg != 0 ? kg : reps) <= 0) continue;
    gains.add((
      name: e.name,
      before: before,
      after: after,
      change: fmtChange(kg: kg, reps: reps),
    ));
  }
  return (
    toBeat: toBeat,
    beaten: [
      for (final e in toBeat)
        if (targetHit(e.target!, e.done)) e,
    ],
    exercisesDone: [
      for (final e in exercises)
        if (e.done.isNotEmpty) e,
    ],
    baselines: [
      for (final e in exercises)
        if (e.done.isNotEmpty && e.last.isEmpty) e,
    ],
    gains: gains,
  );
}
