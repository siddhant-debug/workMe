import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';

class _V1User extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(QueryExecutor e, OpeningDetails d) async {}
}

void main() {
  // These tests open several databases on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('tracker_v2_');
    setCustomMuscles({});
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// A file as the first TestFlight build (schema 1) wrote it.
  Future<File> makeV1File(String name) async {
    final file = File('${dir.path}/$name');
    final exec = NativeDatabase(
      file,
      setup: (raw) {
        raw.execute('''
CREATE TABLE exercises (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  name TEXT NOT NULL UNIQUE, category TEXT NOT NULL, muscle TEXT NOT NULL,
  equipment TEXT NOT NULL);
CREATE TABLE day_plans (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  name TEXT NOT NULL UNIQUE);
CREATE TABLE day_plan_exercises (plan_id INTEGER NOT NULL REFERENCES day_plans (id),
  exercise_id INTEGER NOT NULL REFERENCES exercises (id),
  position INTEGER NOT NULL, PRIMARY KEY (plan_id, exercise_id));
CREATE TABLE workouts (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  plan_id INTEGER NULL REFERENCES day_plans (id),
  started_at INTEGER NOT NULL, ended_at INTEGER NULL);
CREATE TABLE set_entries (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL,
  workout_id INTEGER NOT NULL REFERENCES workouts (id),
  exercise_id INTEGER NOT NULL REFERENCES exercises (id),
  set_index INTEGER NOT NULL, weight_kg REAL NOT NULL,
  reps INTEGER NOT NULL, created_at INTEGER NOT NULL);
INSERT INTO exercises VALUES (1, 'Bench', 'push', 'Chest', 'Barbell');
INSERT INTO exercises VALUES (2, 'Row', 'pull', 'Back', 'Barbell');
INSERT INTO day_plans VALUES (1, 'Push A');
INSERT INTO day_plan_exercises VALUES (1, 1, 0);
INSERT INTO workouts VALUES (1, 1, 1765000000, 1765003000);
INSERT INTO set_entries VALUES (1, 1, 1, 1, 60.0, 10, 1765000100);
INSERT INTO set_entries VALUES (2, 1, 1, 2, 60.0, 9, 1765000200);
PRAGMA user_version = 1;
''');
      },
    );
    await exec.ensureOpen(_V1User());
    await exec.close();
    return file;
  }

  test('an old file is upgraded and keeps every row', () async {
    final file = await makeV1File('v1.sqlite');
    final db = AppDatabase(NativeDatabase(file));

    expect((await db.allDayPlans()).map((p) => p.name), ['Push A']);
    final ex = await db.catalogue();
    expect(ex.map((e) => e.name), ['Bench', 'Row']);
    expect(ex.every((e) => !e.isCustom && e.muscleKeys == null), isTrue);
    expect((await db.setsOf(1, 1)).map((s) => s.reps), [10, 9]);

    // The new table and columns work.
    await db.putSetting('restTimer', 'off');
    expect(await db.setting('restTimer'), 'off');
    await db.addCustomExercise(
      name: 'Landmine press',
      category: ExerciseCategory.push,
      equipment: 'Barbell',
      muscles: (primary: [Muscle.upperChest], secondary: []),
    );
    expect((await db.catalogue()).length, 3);
    await db.close();
  });

  group('settings', () {
    test('a value is kept and can be replaced', () async {
      final db = AppDatabase(NativeDatabase.memory());
      expect(await db.setting('a'), isNull);
      await db.putSetting('a', '1');
      await db.putSetting('a', '2');
      expect(await db.setting('a'), '2');
      await db.close();
    });
  });

  group('own exercises', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.seedCatalogueIfEmpty();
    });
    tearDown(() => db.close());

    test('are saved with their muscles and found by name', () async {
      final id = await db.addCustomExercise(
        name: '  Landmine press ',
        category: ExerciseCategory.push,
        equipment: 'Barbell',
        muscles: (
          primary: [Muscle.upperChest, Muscle.frontDelt],
          secondary: [Muscle.tricepsLateral],
        ),
      );
      final e = (await db.catalogue()).firstWhere((x) => x.id == id);
      expect(e.name, 'Landmine press');
      expect(e.isCustom, isTrue);
      expect(e.category, 'push');
      expect(e.muscle, 'Chest');
      expect(muscleInfo('Landmine press').primary, [
        Muscle.upperChest,
        Muscle.frontDelt,
      ]);
      expect(muscleInfo('Landmine press').secondary, [Muscle.tricepsLateral]);
    });

    test('refuse an empty name and a name already used', () async {
      const m = (primary: [Muscle.lats], secondary: <Muscle>[]);
      expect(
        () => db.addCustomExercise(
          name: '  ',
          category: ExerciseCategory.pull,
          equipment: 'Cable',
          muscles: m,
        ),
        throwsArgumentError,
      );
      expect(
        () => db.addCustomExercise(
          name: 'barbell BENCH press',
          category: ExerciseCategory.push,
          equipment: 'Barbell',
          muscles: m,
        ),
        throwsArgumentError,
      );
      expect(await db.exerciseNameTaken('BARBELL BENCH PRESS'), isTrue);
    });

    test('can be deleted until they are used', () async {
      const m = (primary: [Muscle.lats], secondary: <Muscle>[]);
      final id = await db.addCustomExercise(
        name: 'Mine',
        category: ExerciseCategory.pull,
        equipment: 'Cable',
        muscles: m,
      );
      final used = await db.addCustomExercise(
        name: 'Used one',
        category: ExerciseCategory.pull,
        equipment: 'Cable',
        muscles: m,
      );
      await db.createPlan('Pull', [used]);

      expect(await db.deleteCustomExercise(used), isFalse);
      expect(await db.deleteCustomExercise(id), isTrue);
      expect(
        (await db.catalogue()).map((e) => e.name),
        isNot(contains('Mine')),
      );
      expect(muscleInfo('Mine').primary, isEmpty);
    });

    test('catalogue exercises cannot be deleted', () async {
      final first = (await db.catalogue()).first;
      expect(await db.deleteCustomExercise(first.id), isFalse);
      expect((await db.catalogue()).length, exerciseCatalogue.length);
    });
  });

  group('restoreFrom', () {
    late AppDatabase live;

    Future<File> backupWithOneSession() async {
      final src = AppDatabase(NativeDatabase.memory());
      await src.seedCatalogueIfEmpty();
      final ex = (await src.catalogue()).first;
      final plan = await src.createPlan('From backup', [ex.id]);
      final w = await src.startWorkout(plan, DateTime(2026, 12, 1, 9));
      await src.logSet(w, ex.id, 50, 8, DateTime(2026, 12, 1, 9, 5));
      await src.addCustomExercise(
        name: 'Backup own lift',
        category: ExerciseCategory.legs,
        equipment: 'Machine',
        muscles: (primary: [Muscle.calves], secondary: []),
      );
      await src.putSetting('restTimer', 'on');
      final path = '${dir.path}/backup.sqlite';
      await src.exportTo(path);
      await src.close();
      return File(path);
    }

    setUp(() async {
      live = AppDatabase(NativeDatabase.memory());
      await live.seedCatalogueIfEmpty();
      final ex = (await live.catalogue()).first;
      final plan = await live.createPlan('Old plan', [ex.id]);
      final w = await live.startWorkout(plan, DateTime(2026, 12, 10, 9));
      await live.logSet(w, ex.id, 100, 5, DateTime(2026, 12, 10, 9, 5));
      await live.putSetting('restTimer', 'off');
    });
    tearDown(() => live.close());

    test('replaces plans, sessions and exercises', () async {
      final file = await backupWithOneSession();
      final r = await live.restoreFrom(file.path);

      expect(r, (plans: 1, sessions: 1, sets: 1));
      expect((await live.allDayPlans()).map((p) => p.name), ['From backup']);
      final history = await live.history();
      expect(history.single.exercises.single.sets.single.weightKg, 50);
      expect(
        (await live.catalogue()).map((e) => e.name),
        contains('Backup own lift'),
      );
      expect(muscleInfo('Backup own lift').primary, [Muscle.calves]);
      // The setting of this phone was not touched by the file's value.
      expect(await live.setting('restTimer'), 'off');
    });

    const training = {
      'name': 'Sam',
      'age': '30',
      'weightKg': '80.5',
      'repsLow': '6',
      'repsHigh': '9',
      'sets': '4',
      'weeklyGoal': '5',
    };
    const ofThisPhone = [
      'theme',
      'restTimer',
      'autoBackup',
      'keepAwake',
      'backupReminder',
      'lastBackupAt',
      'sessionsAtBackup',
      'setupDone',
    ];

    Future<File> backupWithSettings(Map<String, String> settings) async {
      final file = await backupWithOneSession();
      final src = AppDatabase(NativeDatabase(file));
      for (final s in settings.entries) {
        await src.putSetting(s.key, s.value);
      }
      await src.close();
      return file;
    }

    test('takes the training settings from the backup only', () async {
      for (final key in [...training.keys, ...ofThisPhone]) {
        await live.putSetting(key, 'phone');
      }
      final file = await backupWithSettings({
        ...training,
        for (final key in ofThisPhone) key: 'file',
      });
      await live.restoreFrom(file.path);

      for (final s in training.entries) {
        expect(await live.setting(s.key), s.value, reason: s.key);
      }
      for (final key in ofThisPhone) {
        expect(await live.setting(key), 'phone', reason: key);
      }
    });

    test('a new phone gets them; one not in the backup is left', () async {
      await live.putSetting('age', '41');
      final file = await backupWithSettings({'name': 'Sam'});
      await live.restoreFrom(file.path);

      expect(await live.setting('name'), 'Sam');
      expect(await live.setting('age'), '41');
      expect(await live.setting('sets'), isNull);
    });

    test('going back to the safety copy clears what it never had', () async {
      final file = await backupWithSettings(training);
      final safety = '${dir.path}/before.sqlite';
      await live.restoreFrom(file.path, safetyCopyPath: safety);
      await live.restoreFrom(
        safety,
        safetyCopyPath: safety,
        exactSettings: true,
      );

      for (final key in training.keys) {
        expect(await live.setting(key), isNull, reason: key);
      }
      expect(await live.setting('restTimer'), 'off');
    });

    test('a backup without settings leaves this phone\'s', () async {
      await live.putSetting('name', 'Sam');
      final v1 = await makeV1File('no-settings.sqlite');
      await live.restoreFrom(v1.path);

      expect(await live.setting('name'), 'Sam');
      expect(await live.setting('restTimer'), 'off');
    });

    test('keeps a copy of the data it replaces', () async {
      final file = await backupWithOneSession();
      final safety = '${dir.path}/before.sqlite';
      await live.restoreFrom(file.path, safetyCopyPath: safety);

      final old = AppDatabase(NativeDatabase(File(safety)));
      expect((await old.allDayPlans()).map((p) => p.name), ['Old plan']);
      await old.close();
    });

    test('a text file is refused and nothing changes', () async {
      final bad = File('${dir.path}/notes.sqlite')
        ..writeAsStringSync('this is not a database');
      await expectLater(
        live.restoreFrom(bad.path),
        throwsA(isA<BackupException>()),
      );
      expect((await live.allDayPlans()).map((p) => p.name), ['Old plan']);
      expect((await live.history()).length, 1);
    });

    test('another sqlite file is refused and nothing changes', () async {
      final other = File('${dir.path}/other.sqlite');
      final exec = NativeDatabase(
        other,
        setup: (raw) => raw.execute('CREATE TABLE notes (t TEXT);'),
      );
      await exec.ensureOpen(_V1User());
      await exec.close();

      await expectLater(
        live.restoreFrom(other.path),
        throwsA(isA<BackupException>()),
      );
      expect((await live.allDayPlans()).map((p) => p.name), ['Old plan']);
    });

    test('a missing file is refused', () async {
      await expectLater(
        live.restoreFrom('${dir.path}/nope.sqlite'),
        throwsA(isA<BackupException>()),
      );
    });

    test('a backup from the first build is upgraded and restored', () async {
      final v1 = await makeV1File('old-backup.sqlite');
      final r = await live.restoreFrom(v1.path);
      expect(r, (plans: 1, sessions: 1, sets: 2));
      expect((await live.allDayPlans()).map((p) => p.name), ['Push A']);
      expect((await live.catalogue()).map((e) => e.name), ['Bench', 'Row']);
    });

    test('the file picked is left as it was', () async {
      final file = await backupWithOneSession();
      final before = file.readAsBytesSync();
      await live.restoreFrom(file.path);
      expect(file.readAsBytesSync(), before);
    });
  });
}
