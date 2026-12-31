/// A split is a list of days that repeats: a plan id, or null for rest.
library;

import 'stats.dart';

/// One past session that was done with a plan.
typedef PlanSession = ({int planId, DateTime date});

/// Where the split stands today.
///
/// [current] is the day of the split that today is; [upNext] is the next day
/// with a plan (the same one unless [rest]). [trainedToday] is true when the
/// last session of the split was today.
typedef SplitNext = ({int current, int upNext, bool rest, bool trainedToday});

/// Null when the split has no plan day.
///
/// The position comes from [history], oldest first: each session moves it to
/// the next day with that plan, so missed days wait and training another day
/// of the split carries on from there. Sessions of other plans are ignored.
/// Rest days after the last session pass one calendar day each. A split of
/// seven days is a week: it starts again from its first day each Monday.
SplitNext? nextInSplit(
  List<int?> days,
  List<PlanSession> history,
  DateTime today,
) {
  final first = days.indexWhere((d) => d != null);
  if (first < 0) return null;
  final n = days.length;
  int? done;
  DateTime? doneOn;
  for (final (i, date) in _walk(days, history, today)) {
    done = i;
    doneOn = date;
  }
  if (done == null) {
    return (current: first, upNext: first, rest: false, trainedToday: false);
  }
  var rests = 0;
  while (days[(done + 1 + rests) % n] == null) {
    rests++;
  }
  final upNext = (done + 1 + rests) % n;
  final since = _dayNumber(today) - _dayNumber(doneOn!);
  final rest = rests > 0 && since <= rests;
  return (
    current: rest ? (done + (since < 1 ? 1 : since)) % n : upNext,
    upNext: upNext,
    rest: rest,
    trainedToday: since <= 0,
  );
}

/// The place of [days] each session of [history] lands on, with its date.
Iterable<(int, DateTime)> _walk(
  List<int?> days,
  List<PlanSession> history,
  DateTime today,
) sync* {
  final n = days.length;
  var from = 0;
  final monday = weekStart(today);
  for (final s in history) {
    if (n == 7 && s.date.isBefore(monday)) continue;
    for (var k = 0; k < n; k++) {
      final i = (from + k) % n;
      if (days[i] == s.planId) {
        yield (i, s.date);
        from = (i + 1) % n;
        break;
      }
    }
  }
}

int _dayNumber(DateTime d) =>
    DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
