import 'format.dart';
import 'stats.dart';
import 'suggestion.dart';

/// One exercise and its sessions inside the chosen range, oldest first.
typedef LiftHistory = ({int id, bool bodyweight, List<SessionSets> sessions});

/// A lift whose best set improved from the first session to the last.
typedef LiftUp = ({int id, SetLog before, SetLog after, String change});

/// The lifts that went up: heavier, or more reps at the same weight. The
/// largest gain in estimated 1RM, in percent, comes first. Bodyweight lifts
/// come after the others, by reps gained.
List<LiftUp> liftsUp(List<LiftHistory> lifts) {
  final found = <({LiftUp up, bool bodyweight, double gain, int order})>[];
  for (final (i, lift) in lifts.indexed) {
    if (lift.sessions.length < 2) continue;
    final first = lift.sessions.first.sets;
    final last = lift.sessions.last.sets;
    final before = bestSet(first)!;
    final after = bestSet(last)!;
    final kg = roundKg(after.weightKg - before.weightKg);
    final reps = after.reps - before.reps;
    // The weight decides; reps only count at the same weight.
    if ((kg != 0 ? kg : reps) <= 0) continue;
    final double gain;
    if (lift.bodyweight) {
      gain = reps.toDouble();
    } else {
      final was = bestOneRepMax(first);
      // Any gain from 0 kg is above every percentage.
      gain = was == 0 ? double.infinity : (bestOneRepMax(last) - was) / was;
    }
    found.add((
      up: (
        id: lift.id,
        before: before,
        after: after,
        change: kg != 0 ? fmtChange(kg: kg) : fmtChange(reps: reps),
      ),
      bodyweight: lift.bodyweight,
      gain: gain,
      order: i,
    ));
  }
  found.sort((a, b) {
    if (a.bodyweight != b.bodyweight) return a.bodyweight ? 1 : -1;
    final byGain = b.gain.compareTo(a.gain);
    return byGain != 0 ? byGain : a.order - b.order;
  });
  return [for (final f in found) f.up];
}
