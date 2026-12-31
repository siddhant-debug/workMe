// What the Compare screen says beyond the comparison itself, and what each
// side of its switch opens on. No Flutter and no database here.

import 'compare.dart';
import 'stats.dart';

String _count(int n, String noun) => n == 1 ? '1 $noun' : '$n ${noun}s';

/// "1 set and 6 reps fewer, at heavier weights". The weights are named when
/// the volume went the other way from the reps.
String setsRepsLine(CompareSession older, CompareSession newer) {
  ({int sets, int reps, double kg}) totals(CompareSession s) {
    final sets = [for (final e in s.exercises) ...e.sets];
    return (
      sets: sets.length,
      reps: sets.fold(0, (n, x) => n + x.reps),
      kg: volumeKg(sets),
    );
  }

  final a = totals(older);
  final b = totals(newer);
  final sets = b.sets - a.sets;
  final reps = b.reps - a.reps;
  String way(int d) => d > 0 ? 'more' : 'fewer';
  final String line;
  if (sets == 0 && reps == 0) {
    line = 'Same sets and reps';
  } else if (sets == 0) {
    line = '${_count(reps.abs(), 'rep')} ${way(reps)}';
  } else if (reps == 0) {
    line = '${_count(sets.abs(), 'set')} ${way(sets)}';
  } else if (sets.sign == reps.sign) {
    line =
        '${_count(sets.abs(), 'set')} and ${_count(reps.abs(), 'rep')} '
        '${way(reps)}';
  } else {
    line =
        '${_count(sets.abs(), 'set')} ${way(sets)}, '
        '${_count(reps.abs(), 'rep')} ${way(reps)}';
  }
  final weights = _weightsWent(older, newer);
  if (reps < 0 && b.kg > a.kg && weights > 0) {
    return '$line, at heavier weights';
  }
  if (reps > 0 && b.kg < a.kg && weights < 0) {
    return '$line, at lighter weights';
  }
  return line;
}

/// 1 when the top weight of a shared exercise rose and none fell, -1 the other
/// way round, 0 otherwise.
int _weightsWent(CompareSession older, CompareSession newer) {
  double top(CompareExercise e) =>
      e.sets.fold(0.0, (m, s) => s.weightKg > m ? s.weightKg : m);
  var up = false;
  var down = false;
  for (final b in newer.exercises) {
    for (final a in older.exercises) {
      if (a.id != b.id || a.sets.isEmpty || b.sets.isEmpty) continue;
      if (top(b) > top(a)) up = true;
      if (top(b) < top(a)) down = true;
    }
  }
  if (up == down) return 0;
  return up ? 1 : -1;
}

/// "3 sessions in both weeks". [olderName] is what the older week is called,
/// as it reads inside a sentence.
String sessionsLine(int newer, int older, String olderName) => newer == older
    ? '${_count(newer, 'session')} in both weeks'
    : '${_count(newer, 'session')}, $older $olderName';

const _days = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The days from Monday to [weekday], 1 being Monday.
String weekdayRange(int weekday) =>
    weekday == 1 ? _days.first : 'Monday to ${_days[weekday - 1]}';

/// A plan in the week view. [later] is set when it was done in the older week
/// only after the days that are compared.
typedef WeekPlan = ({String name, double? olderKg, double? newerKg, bool later});

/// The two weeks as they are compared. Against this week, both stop at today's
/// weekday ([sameDays]), and the plans of the older week that are not done yet
/// are [toCome] with the kg of that whole week. The sessions in [noPlan] are
/// those of deleted plans, which are never still to come.
({
  List<CompareSession> sessions,
  bool sameDays,
  List<WeekPlan> plans,
  List<({String name, double kg})> toCome,
})
weekSides(
  List<CompareSession> all,
  DateTime firstWeek,
  DateTime secondWeek,
  DateTime now, {
  Set<int> noPlan = const {},
}) {
  final olderFirst = !firstWeek.isAfter(secondWeek);
  final older = weekStart(olderFirst ? firstWeek : secondWeek);
  final newer = weekStart(olderFirst ? secondWeek : firstWeek);
  final sameDays = newer == weekStart(now);
  final sessions = [
    for (final s in all)
      if (!sameDays ||
          weekStart(s.start) != older ||
          s.start.weekday <= now.weekday)
        s,
  ];
  final compared = planTotals(sessions, older, newer);
  if (!sameDays) {
    return (
      sessions: sessions,
      sameDays: false,
      plans: [
        for (final p in compared)
          (name: p.name, olderKg: p.olderKg, newerKg: p.newerKg, later: false),
      ],
      toCome: const [],
    );
  }
  final whole = planTotals(all, older, newer);
  final wholeOlder = {
    for (final p in whole)
      if (p.olderKg != null) p.name: p.olderKg!,
  };
  final planned = planTotals(
    all.where((s) => !noPlan.contains(s.id)),
    older,
    newer,
  );
  final wholePlanned = {
    for (final p in planned)
      if (p.olderKg != null) p.name: p.olderKg!,
  };
  // A deleted plan's session this week does not do a plan of the same name.
  final donePlanned = {
    for (final p in planTotals(
      sessions.where((s) => !noPlan.contains(s.id)),
      older,
      newer,
    ))
      if (p.newerKg != null) p.name,
  };
  return (
    sessions: sessions,
    sameDays: true,
    plans: [
      for (final p in compared)
        if (p.newerKg != null)
          (
            name: p.name,
            olderKg: p.olderKg,
            newerKg: p.newerKg,
            later: p.olderKg == null && wholeOlder.containsKey(p.name),
          ),
    ],
    toCome: [
      for (final e in wholePlanned.entries)
        if (!donePlanned.contains(e.key)) (name: e.key, kg: e.value),
    ],
  );
}

/// The Mondays of this week and last week, when both have something to compare.
({DateTime older, DateTime newer})? defaultWeeks(
  Iterable<CompareSession> all,
  DateTime now,
) {
  final newer = weekStart(now);
  final older = DateTime(newer.year, newer.month, newer.day - 7);
  // Against this week, last week counts only up to today's weekday.
  bool has(DateTime week) => all.any(
    (s) =>
        canCompare(s) &&
        weekStart(s.start) == week &&
        s.start.weekday <= now.weekday,
  );
  return has(older) && has(newer) ? (older: older, newer: newer) : null;
}

/// The latest session with sets and the one before it on the same plan. A
/// session of a deleted plan has no [planId], so nothing is its plan.
({CompareSession older, CompareSession newer})? latestPair(
  Iterable<({int? planId, CompareSession session})> all,
) {
  final done = [
    for (final s in all)
      if (canCompare(s.session)) s,
  ]..sort((a, b) {
    final byStart = b.session.start.compareTo(a.session.start);
    return byStart != 0 ? byStart : b.session.id.compareTo(a.session.id);
  });
  if (done.isEmpty || done.first.planId == null) return null;
  for (final s in done.skip(1)) {
    if (s.planId == done.first.planId) {
      return (older: s.session, newer: done.first.session);
    }
  }
  return null;
}
