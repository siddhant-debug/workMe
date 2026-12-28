import 'stats.dart';

/// The day of the best set in [sessions] (oldest first): the latest one when
/// the same best set was done more than once. Null with no sets.
DateTime? bestSetDate(List<SessionSets> sessions) {
  final best = bestSet([for (final s in sessions) ...s.sets]);
  if (best == null) return null;
  for (final s in sessions.reversed) {
    for (final set in s.sets) {
      if (set.weightKg == best.weightKg && set.reps == best.reps) return s.date;
    }
  }
  return null;
}
