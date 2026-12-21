import '../db/database.dart';

/// How long after a backup the app asks for the next one.
const backupRemindAfterDays = 14;

enum BackupLevel {
  /// No sessions yet, so there is nothing to lose.
  nothingToSave,

  /// Sessions exist and no backup was ever made.
  never,

  /// A recent backup, or no new sessions since it.
  ok,

  /// The last backup is old and there are new sessions since.
  due,
}

typedef BackupStatus = ({
  BackupLevel level,
  DateTime? lastAt,
  int sessionsSince, // sessions logged after the last backup
});

BackupStatus backupStatus({
  required DateTime? lastBackupAt,
  required int sessionsAtBackup,
  required int sessionsNow,
  required DateTime now,
}) {
  if (lastBackupAt == null) {
    return (
      level: sessionsNow == 0 ? BackupLevel.nothingToSave : BackupLevel.never,
      lastAt: null,
      sessionsSince: sessionsNow,
    );
  }
  final since = sessionsNow > sessionsAtBackup
      ? sessionsNow - sessionsAtBackup
      : 0;
  final days = _days(lastBackupAt, now);
  return (
    level: since > 0 && days >= backupRemindAfterDays
        ? BackupLevel.due
        : BackupLevel.ok,
    lastAt: lastBackupAt,
    sessionsSince: since,
  );
}

int _days(DateTime from, DateTime to) => DateTime(
  to.year,
  to.month,
  to.day,
).difference(DateTime(from.year, from.month, from.day)).inDays;

/// "today", "yesterday", "5 days ago", "3 weeks ago", "4 months ago".
String agoText(DateTime then, DateTime now) {
  final d = _days(then, now);
  if (d <= 0) return 'today';
  if (d == 1) return 'yesterday';
  if (d < 14) return '$d days ago';
  if (d < 60) return '${d ~/ 7} weeks ago';
  return '${d ~/ 30} months ago';
}

String _two(int n) => n.toString().padLeft(2, '0');

String _stamp(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';

String backupFileName(DateTime now) => 'tracker-backup-${_stamp(now)}.sqlite';

String csvFileName(DateTime now) => 'tracker-sets-${_stamp(now)}.csv';

String _cell(String s) =>
    s.contains(RegExp('[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;

/// Every set of every session as CSV, oldest session first:
/// date, time, plan, exercise, set, weight_kg, reps.
/// A bodyweight exercise's weight is the extra weight (0 for none).
String setsToCsv(List<WorkoutDetail> history) {
  final out = StringBuffer('date,time,plan,exercise,set,weight_kg,reps\n');
  for (final w in history.reversed) {
    final t = w.workout.startedAt;
    for (final e in w.exercises) {
      for (final s in e.sets) {
        out.writeln(
          [
            _stamp(t),
            '${_two(t.hour)}:${_two(t.minute)}',
            _cell(w.planName ?? ''),
            _cell(e.exercise.name),
            s.setIndex,
            s.weightKg == s.weightKg.roundToDouble()
                ? s.weightKg.toInt()
                : s.weightKg,
            s.reps,
          ].join(','),
        );
      }
    }
  }
  return out.toString();
}
