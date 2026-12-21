import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/backup.dart';

void main() {
  final now = DateTime(2026, 12, 20, 12);

  group('backupStatus', () {
    test('nothing to save before the first session', () {
      final s = backupStatus(
        lastBackupAt: null,
        sessionsAtBackup: 0,
        sessionsNow: 0,
        now: now,
      );
      expect(s.level, BackupLevel.nothingToSave);
    });

    test('never backed up once there are sessions', () {
      final s = backupStatus(
        lastBackupAt: null,
        sessionsAtBackup: 0,
        sessionsNow: 3,
        now: now,
      );
      expect(s.level, BackupLevel.never);
      expect(s.sessionsSince, 3);
    });

    test('a recent backup is fine even with new sessions', () {
      final s = backupStatus(
        lastBackupAt: now.subtract(const Duration(days: 5)),
        sessionsAtBackup: 3,
        sessionsNow: 5,
        now: now,
      );
      expect(s.level, BackupLevel.ok);
      expect(s.sessionsSince, 2);
    });

    test('an old backup is due when there are new sessions', () {
      final s = backupStatus(
        lastBackupAt: now.subtract(const Duration(days: 14)),
        sessionsAtBackup: 3,
        sessionsNow: 4,
        now: now,
      );
      expect(s.level, BackupLevel.due);
      expect(s.sessionsSince, 1);
    });

    test('an old backup is fine when nothing new was logged', () {
      final s = backupStatus(
        lastBackupAt: now.subtract(const Duration(days: 90)),
        sessionsAtBackup: 3,
        sessionsNow: 3,
        now: now,
      );
      expect(s.level, BackupLevel.ok);
      expect(s.sessionsSince, 0);
    });

    test('deleting sessions never gives a negative count', () {
      final s = backupStatus(
        lastBackupAt: now,
        sessionsAtBackup: 10,
        sessionsNow: 4,
        now: now,
      );
      expect(s.sessionsSince, 0);
    });
  });

  test('agoText counts calendar days', () {
    expect(agoText(DateTime(2026, 12, 20, 1), now), 'today');
    expect(agoText(DateTime(2026, 12, 19, 23), now), 'yesterday');
    expect(agoText(DateTime(2026, 12, 15), now), '5 days ago');
    expect(agoText(DateTime(2026, 12, 1), now), '2 weeks ago');
    expect(agoText(DateTime(2026, 9, 1), now), '3 months ago');
  });

  test('file names carry the date', () {
    expect(backupFileName(now), 'tracker-backup-2026-12-20.sqlite');
    expect(csvFileName(now), 'tracker-sets-2026-12-20.csv');
  });

  group('setsToCsv', () {
    test('writes one line per set, oldest session first', () async {
      final db = AppDatabase(NativeDatabase.memory());
      await db.seedCatalogueIfEmpty();
      final ex = await db.catalogue();
      final plan = await db.createPlan('Push, "A"', [ex[0].id, ex[1].id]);
      final w1 = await db.startWorkout(plan, DateTime(2026, 12, 14, 9, 5));
      await db.logSet(w1, ex[0].id, 60, 10, DateTime(2026, 12, 14, 9, 6));
      await db.logSet(w1, ex[0].id, 62.5, 8, DateTime(2026, 12, 14, 9, 8));
      final w2 = await db.startWorkout(plan, DateTime(2026, 12, 18, 18));
      await db.logSet(w2, ex[1].id, 20, 12, DateTime(2026, 12, 18, 18, 2));

      final csv = setsToCsv(await db.history());
      final lines = csv.trim().split('\n');
      expect(lines.first, 'date,time,plan,exercise,set,weight_kg,reps');
      expect(lines.length, 4);
      expect(lines[1], '2026-12-14,09:05,"Push, ""A""",${ex[0].name},1,60,10');
      expect(lines[2], '2026-12-14,09:05,"Push, ""A""",${ex[0].name},2,62.5,8');
      expect(lines[3], startsWith('2026-12-18,18:00,'));
      await db.close();
    });

    test('an empty history is only the header', () {
      expect(setsToCsv(const []), 'date,time,plan,exercise,set,weight_kg,reps\n');
    });
  });

  group('muscle text', () {
    test('round trips main and helping muscles', () {
      const info = (
        primary: [Muscle.upperChest, Muscle.lowerChest],
        secondary: [Muscle.frontDelt],
      );
      final back = decodeMuscles(encodeMuscles(info));
      expect(back.primary, info.primary);
      expect(back.secondary, info.secondary);
    });

    test('null, empty and unknown names do not fail', () {
      expect(decodeMuscles(null).primary, isEmpty);
      expect(decodeMuscles('|').primary, isEmpty);
      final m = decodeMuscles('lats,notAMuscle|');
      expect(m.primary, [Muscle.lats]);
    });
  });
}
