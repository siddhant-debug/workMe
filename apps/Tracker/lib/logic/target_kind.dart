import 'format.dart';
import 'stats.dart';
import 'suggestion.dart';

enum TargetKind { beat, match, fresh }

/// Whether the target asks for more than the best set of last time.
TargetKind targetKind(List<SetLog> last, Target? target) {
  final best = bestSet(last);
  if (best == null || target == null) return TargetKind.fresh;
  if (target.weightKg > best.weightKg) return TargetKind.beat;
  if (target.weightKg == best.weightKg && target.reps > best.reps) {
    return TargetKind.beat;
  }
  return TargetKind.match;
}

/// "+2.5 kg", "+2 reps", "repeat" or "set a baseline".
String targetHint(List<SetLog> last, Target? target) {
  switch (targetKind(last, target)) {
    case TargetKind.fresh:
      return 'set a baseline';
    case TargetKind.match:
      return 'repeat';
    case TargetKind.beat:
      final best = bestSet(last)!;
      final kg = roundKg(target!.weightKg - best.weightKg);
      return kg != 0
          ? fmtChange(kg: kg)
          : fmtChange(reps: target.reps - best.reps);
  }
}

/// True when one set reached the target: heavier, or the same weight with at
/// least the target reps.
bool targetHit(Target target, List<SetLog> done) => done.any(
  (s) =>
      s.weightKg > target.weightKg ||
      (s.weightKg == target.weightKg && s.reps >= target.reps),
);
