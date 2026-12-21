import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('tracker_backup_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('exportTo writes a copy that opens with the same data', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final ex = (await db.catalogue()).first;
    final planId = await db.createPlan('My plan', [ex.id]);
    final w = await db.startWorkout(planId, DateTime(2026, 12, 18, 18));
    await db.logSet(w, ex.id, 60, 10, DateTime(2026, 12, 18, 18, 5));

    final path = '${dir.path}/backup.sqlite';
    await db.exportTo(path);
    await db.close();

    final copy = AppDatabase(NativeDatabase(File(path)));
    expect((await copy.allDayPlans()).map((p) => p.name), ['My plan']);
    final sets = await copy.setsOf(w, ex.id);
    expect(sets.single.weightKg, 60);
    expect(sets.single.reps, 10);
    await copy.close();
  });

  test('exportTo replaces an older backup at the same path', () async {
    final path = '${dir.path}/backup.sqlite';
    final db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    await db.exportTo(path);
    await db.exportTo(path);
    await db.close();
    expect(File(path).existsSync(), isTrue);
  });
}
