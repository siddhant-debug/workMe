import 'suggestion.dart';

const weeklySessionGoal = 5;

double volumeKg(List<SetLog> sets) =>
    sets.fold(0.0, (sum, s) => sum + s.weightKg * s.reps);

/// The share of [sets] with at least [reps] reps.
double shareOfSetsAtLeast8(List<SetLog> sets, {int reps = minReps}) {
  if (sets.isEmpty) return 0;
  return sets.where((s) => s.reps >= reps).length / sets.length;
}

/// Heaviest weight, then the most reps at that weight.
SetLog? bestSet(List<SetLog> sets) {
  SetLog? best;
  for (final s in sets) {
    if (best == null ||
        s.weightKg > best.weightKg ||
        (s.weightKg == best.weightKg && s.reps > best.reps)) {
      best = s;
    }
  }
  return best;
}

/// Epley estimate of the heaviest single: weight × (1 + reps / 30).
double estimatedOneRepMax(SetLog s) => s.weightKg * (1 + s.reps / 30);

/// The best estimate over all [sets], 0 when there are none.
double bestOneRepMax(List<SetLog> sets) =>
    sets.map(estimatedOneRepMax).fold(0.0, (a, b) => a > b ? a : b);

/// A longer pause than this is time away from the gym, not a rest.
const longestPause = Duration(minutes: 60);

/// How long a session took, in whole minutes, at least 1. Pauses longer than
/// [longestPause] are left out, so a session that was continued in the evening
/// does not count the whole day.
int sessionMinutes(DateTime start, DateTime end, Iterable<DateTime> setTimes) {
  final points = [
    start,
    for (final t in setTimes)
      if (t.isAfter(start) && t.isBefore(end)) t,
    end,
  ]..sort();
  var total = Duration.zero;
  for (var i = 1; i < points.length; i++) {
    final gap = points[i].difference(points[i - 1]);
    if (gap <= longestPause) total += gap;
  }
  return total.inMinutes < 1 ? 1 : total.inMinutes;
}

/// Monday 00:00 of the week that contains [d].
DateTime weekStart(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - DateTime.monday));

/// What one exercise got in one week (or one day): [start] is its first day.
class PeriodTotals {
  const PeriodTotals(this.start, this.volumeKg, this.sets, this.sessions);
  final DateTime start;
  final double volumeKg;
  final int sets;
  final int sessions;
}

/// One session of one exercise (the same shape as `ExerciseSession`).
typedef SessionSets = ({DateTime date, List<SetLog> sets});

List<PeriodTotals> _totals(
  List<SessionSets> sessions,
  DateTime first,
  int count,
  int stepDays,
) {
  final volume = List<double>.filled(count, 0);
  final sets = List<int>.filled(count, 0);
  final n = List<int>.filled(count, 0);
  for (final s in sessions) {
    // Calendar days only: a clock change must not move a session.
    final i = _dayNumber(s.date) - _dayNumber(first);
    if (i < 0) continue;
    final slot = i ~/ stepDays;
    if (slot >= count) continue;
    volume[slot] += volumeKg(s.sets);
    sets[slot] += s.sets.length;
    n[slot] += 1;
  }
  return [
    for (var k = 0; k < count; k++)
      PeriodTotals(
        DateTime(first.year, first.month, first.day + k * stepDays),
        volume[k],
        sets[k],
        n[k],
      ),
  ];
}

/// Whole days since 1 Jan 1970, counted on the calendar date alone.
int _dayNumber(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;

/// [weeks] weeks, Monday to Sunday, oldest first; the last is the week of
/// [today]. A week with no sessions is all zeros.
List<PeriodTotals> weeklyTotals(
  List<SessionSets> sessions,
  DateTime today,
  int weeks,
) {
  final monday = weekStart(today);
  final first = DateTime(monday.year, monday.month, monday.day - 7 * (weeks - 1));
  return _totals(sessions, first, weeks, 7);
}

/// The seven days of the week of [today], Monday first.
List<PeriodTotals> dailyTotals(List<SessionSets> sessions, DateTime today) =>
    _totals(sessions, weekStart(today), 7, 1);

/// How many of [sessionDates] fall in each week, by its Monday.
Map<DateTime, int> _perWeek(List<DateTime> sessionDates) {
  final perWeek = <DateTime, int>{};
  for (final d in sessionDates) {
    final w = weekStart(d);
    perWeek[w] = (perWeek[w] ?? 0) + 1;
  }
  return perWeek;
}

/// Whether each of the last 5 weeks had at least [goal] sessions, oldest
/// first; the last is the week of [today].
List<bool> recentWeeks(
  List<DateTime> sessionDates,
  DateTime today, {
  int goal = weeklySessionGoal,
}) {
  final perWeek = _perWeek(sessionDates);
  final monday = weekStart(today);
  return [
    for (var back = 4; back >= 0; back--)
      (perWeek[DateTime(monday.year, monday.month, monday.day - 7 * back)] ??
              0) >=
          goal,
  ];
}

/// Weeks in a row with at least [goal] sessions. A current week that has not
/// reached the goal yet does not break the streak.
int weekStreak(
  List<DateTime> sessionDates,
  DateTime today, {
  int goal = weeklySessionGoal,
}) {
  final perWeek = _perWeek(sessionDates);
  var week = weekStart(today);
  if ((perWeek[week] ?? 0) < goal) {
    week = DateTime(week.year, week.month, week.day - 7);
  }
  var streak = 0;
  while ((perWeek[week] ?? 0) >= goal) {
    streak++;
    week = DateTime(week.year, week.month, week.day - 7);
  }
  return streak;
}

/// The days trained since the first week of the [weekStreak], this week's
/// included. 0 without a streak.
int streakDays(
  List<DateTime> sessionDates,
  DateTime today, {
  int goal = weeklySessionGoal,
}) {
  final streak = weekStreak(sessionDates, today, goal: goal);
  if (streak == 0) return 0;
  final week = weekStart(today);
  final reached =
      sessionDates.where((d) => weekStart(d) == week).length >= goal;
  final weeksBack = reached ? streak - 1 : streak;
  final from = DateTime(week.year, week.month, week.day - 7 * weeksBack);
  return {
    for (final d in sessionDates)
      if (!d.isBefore(from)) _dayNumber(d),
  }.length;
}
