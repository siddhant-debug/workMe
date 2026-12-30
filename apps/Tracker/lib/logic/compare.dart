// Everything the comparison of two workouts decides. No Flutter and no
// database here: the screen only draws what these functions return.

import '../data/similar_exercises.dart';
import 'format.dart';
import 'stats.dart';
import 'suggestion.dart';
import 'volume_change.dart';

typedef CompareExercise = ({
  int id,
  String name,
  bool bodyweight,
  List<SetLog> sets,
});

typedef CompareSession = ({
  int id,
  String name,
  DateTime start,
  bool finished,
  List<CompareExercise> exercises,
});

/// [neutral] is a change that is neither good nor bad, because the two sides
/// are different exercises.
enum Direction { up, down, same, neutral }

typedef Change = ({Direction direction, String text});

/// One line of a comparison: "Reps  24 → 38  +14".
typedef CompareRow = ({
  String label,
  String before,
  String after,
  Change change,
});

/// The sets with the same number. A side is null when it has no such set.
typedef SetPair = ({int number, String? before, String? after, Change change});

typedef ExerciseComparison = ({
  CompareExercise older,
  CompareExercise newer,
  bool sameExercise,
  List<CompareRow> rows,
  List<SetPair> sets,
});

typedef WorkoutComparison = ({
  CompareSession older,
  CompareSession newer,
  List<CompareRow> totals,
  List<ExerciseComparison> same, // in the newer session's order
  List<CompareExercise> onlyOlder,
  List<CompareExercise> onlyNewer,
});

enum PickGroup { same, similar, other }

/// [group] is null when nothing is chosen on the other side yet.
typedef PickOption = ({PickGroup? group, CompareExercise exercise});

/// Shown when the two sides have no change that means anything.
const noChange = '–';

/// A session without sets has nothing to compare.
bool canCompare(CompareSession s) => s.exercises.any((e) => e.sets.isNotEmpty);

/// Compares two sessions. The one that started first is the older one,
/// whichever is given first.
WorkoutComparison compareWorkouts(CompareSession a, CompareSession b) {
  final byStart = a.start.compareTo(b.start);
  final aFirst = byStart != 0 ? byStart < 0 : a.id <= b.id;
  final older = aFirst ? a : b;
  final newer = aFirst ? b : a;

  final olderIds = {for (final e in older.exercises) e.id};
  final newerIds = {for (final e in newer.exercises) e.id};
  return (
    older: older,
    newer: newer,
    totals: _totalRows(_allSets(older), _allSets(newer)),
    same: [
      for (final e in newer.exercises)
        if (olderIds.contains(e.id))
          compareExercises(older.exercises.firstWhere((o) => o.id == e.id), e),
    ],
    onlyOlder: [
      for (final e in older.exercises)
        if (!newerIds.contains(e.id)) e,
    ],
    onlyNewer: [
      for (final e in newer.exercises)
        if (!olderIds.contains(e.id)) e,
    ],
  );
}

/// The volume change of the exercises in both workouts, and the rest of the
/// total change. [otherKg] is null when neither workout has other exercises.
({int shared, double sharedKg, double? otherKg}) volumeSplit(
  WorkoutComparison c,
) {
  final shared = volumeChange(
    volumeKg([for (final e in c.same) ...e.older.sets]),
    volumeKg([for (final e in c.same) ...e.newer.sets]),
  ).kg;
  final total = volumeChange(
    volumeKg(_allSets(c.older)),
    volumeKg(_allSets(c.newer)),
  ).kg;
  return (
    shared: c.same.length,
    sharedKg: shared,
    otherKg: c.onlyOlder.isEmpty && c.onlyNewer.isEmpty
        ? null
        : roundKg(total - shared),
  );
}

/// The sessions of the week of [day] as one, starting on its Monday, so that
/// [compareWorkouts] can compare two weeks. The sets of an exercise are put
/// together in date order.
CompareSession weekSession(Iterable<CompareSession> sessions, DateTime day) {
  final week = _ofWeek(sessions, day);
  final merged = <int, CompareExercise>{};
  for (final s in week) {
    for (final e in s.exercises) {
      merged[e.id] = (
        id: e.id,
        name: e.name,
        bodyweight: e.bodyweight,
        sets: [...?merged[e.id]?.sets, ...e.sets],
      );
    }
  }
  return (
    id: 0,
    name: 'Week',
    start: weekStart(day),
    finished: week.every((s) => s.finished),
    exercises: merged.values.toList(),
  );
}

/// A plan's kg in two weeks. A side is null when the plan was not done then.
typedef PlanTotal = ({String name, double? olderKg, double? newerKg});

/// Each plan done in the week of [a] or of [b]: those of the newer week in the
/// order they were done, then those only in the older one. Plan names are
/// unique, so the name is the plan.
List<PlanTotal> planTotals(
  Iterable<CompareSession> sessions,
  DateTime a,
  DateTime b,
) {
  final aFirst = !a.isAfter(b);
  Map<String, double> kgByPlan(DateTime day) {
    final kg = <String, double>{};
    for (final s in _ofWeek(sessions, day).where(canCompare)) {
      kg[s.name] = roundKg((kg[s.name] ?? 0) + volumeKg(_allSets(s)));
    }
    return kg;
  }

  final older = kgByPlan(aFirst ? a : b);
  final newer = kgByPlan(aFirst ? b : a);
  return [
    for (final name in {...newer.keys, ...older.keys})
      (name: name, olderKg: older[name], newerKg: newer[name]),
  ];
}

/// Compares any two exercises, the same one or not.
ExerciseComparison compareExercises(
  CompareExercise older,
  CompareExercise newer,
) {
  final same = older.id == newer.id;
  // The app stores only the added weight of a bodyweight exercise, so its
  // weights say nothing next to those of a weighted one.
  final weightsCompare = older.bodyweight == newer.bodyweight;

  Change judge(Change c) =>
      same ? c : (direction: Direction.neutral, text: c.text);
  const unknown = (direction: Direction.neutral, text: noChange);

  final bestOld = bestSet(older.sets);
  final bestNew = bestSet(newer.sets);
  String write(SetLog s, CompareExercise e) =>
      fmtSets([s], bodyweight: e.bodyweight);

  final count = older.sets.length > newer.sets.length
      ? older.sets.length
      : newer.sets.length;
  return (
    older: older,
    newer: newer,
    sameExercise: same,
    rows: [
      for (final r in _totalRows(older.sets, newer.sets))
        (
          label: r.label,
          before: r.before,
          after: r.after,
          change: r.label == 'Volume' && !weightsCompare
              ? unknown
              : judge(r.change),
        ),
      if (bestOld != null && bestNew != null)
        (
          label: 'Best set',
          before: write(bestOld, older),
          after: write(bestNew, newer),
          change: weightsCompare ? judge(setChange(bestOld, bestNew)) : unknown,
        ),
    ],
    sets: [
      for (var i = 0; i < count; i++)
        _pair(
          i + 1,
          i < older.sets.length ? older.sets[i] : null,
          i < newer.sets.length ? newer.sets[i] : null,
          older,
          newer,
          weightsCompare: weightsCompare,
          judge: judge,
        ),
    ],
  );
}

SetPair _pair(
  int number,
  SetLog? before,
  SetLog? after,
  CompareExercise older,
  CompareExercise newer, {
  required bool weightsCompare,
  required Change Function(Change) judge,
}) {
  final Change change;
  if (before == null) {
    change = judge((direction: Direction.up, text: 'added'));
  } else if (after == null) {
    change = judge((direction: Direction.down, text: 'missing'));
  } else if (!weightsCompare) {
    change = (direction: Direction.neutral, text: noChange);
  } else {
    change = judge(setChange(before, after));
  }
  return (
    number: number,
    before: before == null
        ? null
        : fmtSets([before], bodyweight: older.bodyweight),
    after: after == null
        ? null
        : fmtSets([after], bodyweight: newer.bodyweight),
    change: change,
  );
}

/// The change from one set to another. When weight and reps both change, the
/// weight decides whether it is up or down.
Change setChange(SetLog before, SetLog after) {
  final kg = roundKg(after.weightKg - before.weightKg);
  final reps = after.reps - before.reps;
  return (
    direction: _direction(kg != 0 ? kg : reps),
    text: fmtChange(kg: kg, reps: reps),
  );
}

/// What the picker for one side offers when [chosen] is picked on the other:
/// the same exercise first, then similar ones, then the rest.
List<PickOption> pickOptions(
  CompareExercise? chosen,
  List<CompareExercise> from,
) {
  if (chosen == null) {
    return [for (final e in from) (group: null, exercise: e)];
  }
  PickGroup groupOf(CompareExercise e) {
    if (e.id == chosen.id) return PickGroup.same;
    return areSimilar(e.name, chosen.name)
        ? PickGroup.similar
        : PickGroup.other;
  }

  return [
    for (final g in PickGroup.values)
      for (final e in from)
        if (groupOf(e) == g) (group: g, exercise: e),
  ];
}

/// "Mon 21 Dec", with the year when it is not this one, and the time when
/// [other] is on the same day.
String sessionDate(CompareSession s, CompareSession other, DateTime now) {
  final d = s.start;
  final o = other.start;
  final sameDay = d.year == o.year && d.month == o.month && d.day == o.day;
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    fmtDayDate(d),
    if (d.year != now.year) ' ${d.year}',
    if (sameDay) ', ${two(d.hour)}:${two(d.minute)}',
  ].join();
}

List<SetLog> _allSets(CompareSession s) => [
  for (final e in s.exercises) ...e.sets,
];

/// The sessions in the week of [day], the first one first.
List<CompareSession> _ofWeek(Iterable<CompareSession> sessions, DateTime day) {
  final week = weekStart(day);
  return [
    for (final s in sessions)
      if (weekStart(s.start) == week) s,
  ]..sort((x, y) {
    final byStart = x.start.compareTo(y.start);
    return byStart != 0 ? byStart : x.id.compareTo(y.id);
  });
}

/// A line that counts something in both, such as sessions.
CompareRow countRow(String label, int before, int after) => (
  label: label,
  before: '$before',
  after: '$after',
  change: (
    direction: _direction(after - before),
    text: after == before ? 'same' : fmtSigned(after - before),
  ),
);

Direction _direction(num d) => d > 0
    ? Direction.up
    : d < 0
    ? Direction.down
    : Direction.same;

/// Sets, reps and volume. No volume line when neither side has any, as with
/// bodyweight exercises without added weight.
List<CompareRow> _totalRows(List<SetLog> older, List<SetLog> newer) {
  int reps(List<SetLog> sets) => sets.fold(0, (sum, s) => sum + s.reps);
  final volOld = roundKg(volumeKg(older));
  final volNew = roundKg(volumeKg(newer));
  return [
    countRow('Sets', older.length, newer.length),
    countRow('Reps', reps(older), reps(newer)),
    if (volOld != 0 || volNew != 0)
      (
        label: 'Volume',
        before: fmtAmount(volOld),
        after: '${fmtAmount(volNew)} kg',
        change: _volumeChange(volOld, volNew),
      ),
  ];
}

Change _volumeChange(double before, double after) {
  final kg = roundKg(after - before);
  final percent = before == 0 ? 0 : (kg / before * 100).round();
  final text = fmtChange(kg: kg);
  return (
    direction: _direction(kg),
    text: percent == 0 ? text : '$text (${fmtSigned(percent)}%)',
  );
}
