/// The days of the exercise chart that get a date, out of the session [days]
/// (whole days, ascending): always the last, the first if it fits, then every
/// other one that is at least [minGap] days from those already chosen.
List<int> chartDateDays(List<int> days, {required double minGap}) {
  final chosen = [days.last];
  for (final d in days) {
    if (chosen.every((c) => c != d && (c - d).abs() >= minGap)) chosen.add(d);
  }
  return chosen..sort();
}
