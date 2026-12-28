import 'stats.dart';
import 'suggestion.dart';

typedef DatedSets = ({DateTime start, List<SetLog> sets});

/// The kg moved and the number of sessions in the week of [day].
({double volumeKg, int sessions}) weekTotal(
  Iterable<DatedSets> sessions,
  DateTime day,
) {
  final week = weekStart(day);
  var volume = 0.0;
  var count = 0;
  for (final s in sessions) {
    if (weekStart(s.start) != week) continue;
    volume += volumeKg(s.sets);
    count++;
  }
  return (volumeKg: volume, sessions: count);
}
