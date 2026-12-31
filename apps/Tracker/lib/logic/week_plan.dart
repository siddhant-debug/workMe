/// The Workout tab's week: what was trained and what the split has to come.
library;

import 'format.dart';
import 'split.dart';
import 'stats.dart';

/// One day of this week. [planId] is the plan still to come on it, null on a
/// rest day and on a day that is over.
typedef WeekPlanDay = ({DateTime date, bool trained, int? planId});

/// The seven days, Monday first, and the next workout of the split. [next] may
/// be past Sunday, and is null when the split has none.
typedef WeekPlan = ({
  List<WeekPlanDay> days,
  ({DateTime date, int planId})? next,
});

/// The week of [today]. [history] is as for [nextInSplit]; [trained] is every
/// day with a session, of the split or not, at midnight.
WeekPlan weekPlan(
  List<int?> days, {
  required List<PlanSession> history,
  required Set<DateTime> trained,
  required DateTime today,
}) {
  final now = DateTime(today.year, today.month, today.day);
  final monday = weekStart(now);
  final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
  final at = nextInSplit(days, history, today);
  final first = days.indexWhere((d) => d != null);

  /// What the split has [k] days after today.
  int? planOn(int k) {
    if (at == null) return null;
    if (k == 0) return days[at.current];
    // A week of seven starts again on Monday.
    final date = DateTime(now.year, now.month, now.day + k);
    if (days.length == 7 && !date.isBefore(nextMonday)) {
      return days[(first + date.weekday - DateTime.monday) % 7];
    }
    // After a session of the split, [current] is already tomorrow. A session
    // of another plan leaves a workout waiting, but passes a rest day.
    final waits = at.trainedToday || (trained.contains(now) && !at.rest);
    return days[(at.current + k - (waits ? 1 : 0)) % days.length];
  }

  ({DateTime date, int planId})? next;
  for (var k = trained.contains(now) ? 1 : 0; k <= days.length + 7; k++) {
    final planId = planOn(k);
    if (planId == null) continue;
    next = (date: DateTime(now.year, now.month, now.day + k), planId: planId);
    break;
  }

  final week = <WeekPlanDay>[];
  for (var i = 0; i < 7; i++) {
    final date = DateTime(monday.year, monday.month, monday.day + i);
    final done = trained.contains(date);
    final ahead = date.weekday - now.weekday;
    week.add((
      date: date,
      trained: done,
      planId: done || date.isBefore(now) ? null : planOn(ahead),
    ));
  }
  return (days: week, next: next);
}

/// Short names for the day boxes of a split: "Pull", "Pull 2". Null stays null.
List<String?> dayLabels(List<String?> names) {
  final extra = RegExp(r'^(day|second)$', caseSensitive: false);
  String base(String name) {
    final words = [
      for (final w in name.split(RegExp(r'\s+')))
        if (w.isNotEmpty && !extra.hasMatch(w)) w,
    ];
    final word = words.isEmpty ? name : words.first;
    return word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);
  }

  // A "Second …" plan takes the 2, wherever it comes in the split.
  bool second(String n) => n.toLowerCase().startsWith('second ');
  final distinct = names.nonNulls.toSet();
  final ordered = [
    ...distinct.where((n) => !second(n)),
    ...distinct.where(second),
  ];
  final count = <String, int>{};
  final labels = <String, String>{};
  for (final name in ordered) {
    final b = base(name);
    final n = count[b] = (count[b] ?? 0) + 1;
    labels[name] = n == 1 ? b : '$b $n';
  }
  return [for (final n in names) labels[n]];
}

/// "yesterday", "Monday" within a week, else "24 Dec".
String trainedWhen(DateTime? last, DateTime now) {
  if (last == null) return 'never trained';
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(DateTime.utc(last.year, last.month, last.day))
      .inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 7) return weekdayName(last);
  final date = '${last.day} ${months[last.month - 1]}';
  return last.year == now.year ? date : '$date ${last.year}';
}
