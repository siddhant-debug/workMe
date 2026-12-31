// What History and the session page compare a session or a week against.
// No Flutter and no database here.

import 'compare.dart';
import 'stats.dart';
import 'suggestion.dart';
import 'week_total.dart';

bool _before(CompareSession a, CompareSession b) {
  final byStart = a.start.compareTo(b.start);
  return byStart < 0 || (byStart == 0 && a.id < b.id);
}

/// The sessions of [all] with sets that started before [session], newest first.
List<CompareSession> _earlier(
  CompareSession session,
  Iterable<CompareSession> all,
) => [
  for (final s in all)
    if (canCompare(s) && _before(s, session)) s,
]..sort((a, b) => _before(a, b) ? 1 : -1);

/// The session before [session] in [all], which the caller has already limited
/// to the same plan. Null when there is none.
CompareSession? previousSession(
  CompareSession session,
  Iterable<CompareSession> all,
) => _earlier(session, all).firstOrNull;

/// What an exercise moved: reps for bodyweight, kg otherwise.
double exerciseTotal(CompareExercise e) => e.bodyweight
    ? e.sets.fold(0.0, (sum, s) => sum + s.reps)
    : volumeKg(e.sets);

bool _has(CompareSession s, int exerciseId) =>
    s.exercises.any((e) => e.id == exerciseId && e.sets.isNotEmpty);

/// The sets of the exercise the last time before [session] that it was trained,
/// in any plan. Null the first time.
List<SetLog>? previousSets(
  int exerciseId,
  CompareSession session,
  Iterable<CompareSession> all,
) {
  for (final s in _earlier(session, all)) {
    for (final e in s.exercises) {
      if (e.id == exerciseId && e.sets.isNotEmpty) return e.sets;
    }
  }
  return null;
}

/// Whether a session after [session] has sets of the exercise.
bool trainedLater(
  int exerciseId,
  CompareSession session,
  Iterable<CompareSession> all,
) => all.any((s) => _before(session, s) && _has(s, exerciseId));

/// A weekday (1 is Monday) with its kg this week and last week.
typedef DayKg = ({int weekday, double kg, double lastKg});

/// The week of [now] next to the one before, a day at a time. [days] are the
/// weekdays trained in either week. [ahead] is this week less last week up to
/// today's weekday.
({List<DayKg> days, bool hasLast, double ahead}) weekByDay(
  Iterable<DatedSets> sessions,
  DateTime now,
) {
  final thisWeek = weekStart(now);
  final lastWeek = DateTime(thisWeek.year, thisWeek.month, thisWeek.day - 7);
  final kg = <int, double>{};
  final last = <int, double>{};
  for (final s in sessions) {
    // Without sets it is not a day trained.
    if (s.sets.isEmpty) continue;
    final week = weekStart(s.start);
    final into = week == thisWeek
        ? kg
        : week == lastWeek
        ? last
        : null;
    if (into == null) continue;
    into.update(
      s.start.weekday,
      (v) => v + volumeKg(s.sets),
      ifAbsent: () => volumeKg(s.sets),
    );
  }
  final weekdays = {...kg.keys, ...last.keys}.toList()..sort();
  double upToToday(Map<int, double> week) => week.entries
      .where((e) => e.key <= now.weekday)
      .fold(0.0, (sum, e) => sum + e.value);
  return (
    days: [
      for (final d in weekdays)
        (weekday: d, kg: kg[d] ?? 0, lastKg: last[d] ?? 0),
    ],
    hasLast: last.isNotEmpty,
    ahead: upToToday(kg) - upToToday(last),
  );
}
