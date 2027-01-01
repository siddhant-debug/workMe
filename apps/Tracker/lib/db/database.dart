import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../data/exercise_catalogue.dart';
import '../data/muscles.dart';
import '../logic/split.dart';
import '../logic/suggestion.dart';

part 'database.g.dart';

class Exercises extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  TextColumn get category => text()(); // ExerciseCategory name
  TextColumn get muscle => text()();
  TextColumn get equipment => text()();

  /// True for exercises the user added. The catalogue ones are false.
  BoolColumn get isCustom => boolean().withDefault(const Constant(false))();

  /// Muscles of an own exercise, as `encodeMuscles` writes them. Null for
  /// catalogue exercises, whose muscles are in `lib/data/muscles.dart`.
  TextColumn get muscleKeys => text().nullable()();
}

/// Small settings that belong to this phone, one row each.
class AppSettings extends Table {
  TextColumn get settingKey => text()();
  TextColumn get settingValue => text()();

  @override
  Set<Column> get primaryKey => {settingKey};
}

/// One short note per exercise ("seat 4", "left shoulder pinches").
class ExerciseNotes extends Table {
  IntColumn get exerciseId => integer().references(Exercises, #id)();
  TextColumn get note => text()();

  @override
  Set<Column> get primaryKey => {exerciseId};
}

class DayPlans extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
}

class DayPlanExercises extends Table {
  IntColumn get planId => integer().references(DayPlans, #id)();
  IntColumn get exerciseId => integer().references(Exercises, #id)();
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {planId, exerciseId};
}

/// A main plan: a repeating list of days. At most one is active.
class Splits extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().unique()();
  BoolColumn get isActive => boolean().withDefault(const Constant(false))();
}

class SplitDays extends Table {
  IntColumn get splitId => integer().references(Splits, #id)();
  IntColumn get position => integer()();

  /// Null for a rest day.
  IntColumn get planId => integer().nullable().references(DayPlans, #id)();

  @override
  Set<Column> get primaryKey => {splitId, position};
}

class Workouts extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get planId => integer().nullable().references(DayPlans, #id)();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
}

class SetEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get workoutId => integer().references(Workouts, #id)();
  IntColumn get exerciseId => integer().references(Exercises, #id)();
  IntColumn get setIndex => integer()();
  RealColumn get weightKg => real()();
  IntColumn get reps => integer()();
  DateTimeColumn get createdAt => dateTime()();
}

typedef LoggedExercise = ({Exercise exercise, List<SetEntry> sets});
typedef WorkoutDetail = ({
  Workout workout,
  String? planName, // null once the plan is deleted
  List<LoggedExercise> exercises,
});

/// A backup file could not be used. [message] is fit to show the user.
class BackupException implements Exception {
  BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

typedef RestoreSummary = ({int plans, int sessions, int sets});

@DriftDatabase(
  tables: [
    Exercises,
    AppSettings,
    DayPlans,
    DayPlanExercises,
    Workouts,
    SetEntries,
    ExerciseNotes,
    Splits,
    SplitDays,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      // Drift also calls this for a file from a later version. Going on would
      // drop what this version does not know, so the file is left as it is.
      if (from > to) {
        throw BackupException(
          'This backup is from a newer version. Update the app first.',
        );
      }
      if (from < 2) {
        await m.addColumn(exercises, exercises.isCustom);
        await m.addColumn(exercises, exercises.muscleKeys);
        await m.createTable(appSettings);
      }
      if (from < 3) {
        await m.createTable(exerciseNotes);
      }
      if (from < 4) {
        await m.createTable(splits);
        await m.createTable(splitDays);
      }
    },
  );

  /// The note on an exercise, or an empty string.
  Future<String> noteOf(int exerciseId) async {
    final row = await (select(
      exerciseNotes,
    )..where((n) => n.exerciseId.equals(exerciseId))).getSingleOrNull();
    return row?.note ?? '';
  }

  /// Saves the note of an exercise. An empty note removes it.
  Future<void> setNote(int exerciseId, String note) async {
    final text = note.trim();
    if (text.isEmpty) {
      await (delete(
        exerciseNotes,
      )..where((n) => n.exerciseId.equals(exerciseId))).go();
      return;
    }
    await into(exerciseNotes).insertOnConflictUpdate(
      ExerciseNotesCompanion.insert(exerciseId: Value(exerciseId), note: text),
    );
  }

  Future<String?> setting(String key) async {
    final row = await (select(
      appSettings,
    )..where((s) => s.settingKey.equals(key))).getSingleOrNull();
    return row?.settingValue;
  }

  Future<void> putSetting(String key, String value) =>
      into(appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(settingKey: key, settingValue: value),
      );

  /// True when an exercise with this name exists, ignoring case.
  Future<bool> exerciseNameTaken(String name) async {
    final wanted = name.trim().toLowerCase();
    return (await catalogue()).any((e) => e.name.toLowerCase() == wanted);
  }

  /// Adds an exercise of the user's own. Throws if the name is empty or taken.
  Future<int> addCustomExercise({
    required String name,
    required ExerciseCategory category,
    required String equipment,
    required MuscleInfo muscles,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('The name is empty.');
    if (await exerciseNameTaken(clean)) {
      throw ArgumentError('An exercise with that name already exists.');
    }
    final id = await into(exercises).insert(
      ExercisesCompanion.insert(
        name: clean,
        category: category.name,
        muscle: muscles.primary.isEmpty
            ? 'Other'
            : muscles.primary.first.part.label,
        equipment: equipment,
        isCustom: const Value(true),
        muscleKeys: Value(encodeMuscles(muscles)),
      ),
    );
    await syncCustomMuscles();
    return id;
  }

  /// Removes an own exercise. Refuses (false) for a catalogue exercise and for
  /// one that is in a plan or has logged sets, so no history is lost.
  Future<bool> deleteCustomExercise(int id) async {
    final e = await (select(
      exercises,
    )..where((x) => x.id.equals(id))).getSingleOrNull();
    if (e == null || !e.isCustom) return false;
    final inPlan = await (select(
      dayPlanExercises,
    )..where((p) => p.exerciseId.equals(id))).get();
    final logged = await (select(
      setEntries,
    )..where((s) => s.exerciseId.equals(id))).get();
    if (inPlan.isNotEmpty || logged.isNotEmpty) return false;
    await setNote(id, '');
    await (delete(exercises)..where((x) => x.id.equals(id))).go();
    await syncCustomMuscles();
    return true;
  }

  /// Tells the muscle lookup about the user's own exercises.
  Future<void> syncCustomMuscles() async {
    final own = await (select(
      exercises,
    )..where((e) => e.isCustom.equals(true))).get();
    setCustomMuscles({
      for (final e in own) e.name: decodeMuscles(e.muscleKeys),
    });
  }

  /// Replaces every plan, session and exercise here with those in the backup
  /// at [path]. Name, age, body weight and the training settings are taken
  /// from it too, where it has them. The other settings of this phone are
  /// kept. A copy of what is here now goes to [safetyCopyPath] first, when
  /// given. All or nothing: a bad file throws [BackupException] and leaves
  /// the data as it was.
  ///
  /// With [exactSettings] the file is this phone as it was, so a value it
  /// lacks is cleared.
  Future<RestoreSummary> restoreFrom(
    String path, {
    String? safetyCopyPath,
    bool exactSettings = false,
  }) async {
    final src = File(path);
    if (!src.existsSync()) throw BackupException('That file is not there.');
    final dir = Directory.systemTemp.createTempSync('tracker_restore_');
    try {
      // Work on a copy: opening it may upgrade an older backup's tables.
      final copy = File('${dir.path}/backup.sqlite');
      src.copySync(copy.path);
      // A second database object on purpose, on a different file.
      final warn = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final probe = AppDatabase(NativeDatabase(copy));
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = warn;
      late final RestoreSummary summary;
      try {
        final row = await probe
            .customSelect(
              'SELECT (SELECT COUNT(*) FROM day_plans) AS p, '
              '(SELECT COUNT(*) FROM workouts) AS w, '
              '(SELECT COUNT(*) FROM set_entries) AS s, '
              '(SELECT COUNT(*) FROM exercises) AS e',
            )
            .getSingle();
        if (row.read<int>('e') == 0) {
          throw BackupException('That file has no exercises in it.');
        }
        summary = (
          plans: row.read<int>('p'),
          sessions: row.read<int>('w'),
          sets: row.read<int>('s'),
        );
      } on BackupException {
        rethrow;
      } catch (_) {
        throw BackupException('That file is not a PlusOne backup.');
      } finally {
        await probe.close();
      }

      if (safetyCopyPath != null) await exportTo(safetyCopyPath);

      await customStatement('ATTACH DATABASE ? AS bk', [copy.path]);
      try {
        final tables = <TableInfo>[
          exercises,
          dayPlans,
          dayPlanExercises,
          workouts,
          setEntries,
          exerciseNotes,
          splits,
          splitDays,
        ];
        await transaction(() async {
          for (final t in tables.reversed) {
            await customStatement('DELETE FROM main.${t.actualTableName}');
          }
          for (final t in tables) {
            final cols = t.$columns.map((c) => c.name).join(', ');
            await customStatement(
              'INSERT INTO main.${t.actualTableName} ($cols) '
              'SELECT $cols FROM bk.${t.actualTableName}',
            );
          }
          const mine =
              "setting_key IN ('name', 'age', 'weightKg', 'repsLow', "
              "'repsHigh', 'sets', 'weeklyGoal')";
          if (exactSettings) {
            await customStatement('DELETE FROM main.app_settings WHERE $mine');
          }
          await customStatement(
            'INSERT OR REPLACE INTO main.app_settings '
            '(setting_key, setting_value) '
            'SELECT setting_key, setting_value FROM bk.app_settings '
            'WHERE $mine',
          );
        });
      } finally {
        await customStatement('DETACH DATABASE bk');
      }
      await syncCustomMuscles();
      return summary;
    } finally {
      dir.deleteSync(recursive: true);
    }
  }

  /// Fills the exercise catalogue on first run. No plans are created.
  Future<void> seedCatalogueIfEmpty() async {
    if ((await catalogue()).isNotEmpty) return;
    await batch((b) {
      b.insertAll(exercises, [
        for (final e in exerciseCatalogue)
          ExercisesCompanion.insert(
            name: e.name,
            category: e.category.name,
            muscle: e.muscle,
            equipment: e.equipment,
          ),
      ]);
    });
  }

  /// The catalogue in its listed order, optionally one category only.
  Future<List<Exercise>> catalogue({ExerciseCategory? category}) {
    final q = select(exercises)..orderBy([(e) => OrderingTerm.asc(e.id)]);
    if (category != null) {
      q.where((e) => e.category.equals(category.name));
    }
    return q.get();
  }

  /// A new plan with the exercises in the order given.
  Future<int> createPlan(String name, List<int> exerciseIds) =>
      transaction(() async {
        final planId = await into(
          dayPlans,
        ).insert(DayPlansCompanion.insert(name: name));
        await _insertPlanExercises(planId, exerciseIds);
        return planId;
      });

  /// Replaces the exercises of a plan with those given, in that order.
  Future<void> setPlanExercises(int planId, List<int> exerciseIds) =>
      transaction(() async {
        await (delete(
          dayPlanExercises,
        )..where((p) => p.planId.equals(planId))).go();
        await _insertPlanExercises(planId, exerciseIds);
      });

  Future<void> renamePlan(int planId, String name) =>
      (update(dayPlans)..where((p) => p.id.equals(planId))).write(
        DayPlansCompanion(name: Value(name)),
      );

  /// Deletes a plan. Sessions already done with it are kept, without a plan.
  Future<void> deletePlan(int planId) => transaction(() async {
    await (update(workouts)..where((w) => w.planId.equals(planId))).write(
      const WorkoutsCompanion(planId: Value(null)),
    );
    await (delete(
      dayPlanExercises,
    )..where((p) => p.planId.equals(planId))).go();
    await (delete(splitDays)..where((d) => d.planId.equals(planId))).go();
    await (delete(dayPlans)..where((p) => p.id.equals(planId))).go();
  });

  Future<List<Split>> allSplits() =>
      (select(splits)..orderBy([(s) => OrderingTerm.asc(s.id)])).get();

  Future<Split?> activeSplit() =>
      (select(splits)..where((s) => s.isActive.equals(true))).getSingleOrNull();

  /// The days of a split in order: a plan id, or null for rest.
  Future<List<int?>> daysOfSplit(int splitId) async {
    final rows =
        await (select(splitDays)
              ..where((d) => d.splitId.equals(splitId))
              ..orderBy([(d) => OrderingTerm.asc(d.position)]))
            .get();
    return [for (final r in rows) r.planId];
  }

  /// Creates a split, or replaces the one with [id]. A new split becomes the
  /// active one when none is.
  Future<int> saveSplit({
    int? id,
    required String name,
    required List<int?> days,
  }) => transaction(() async {
    final int splitId;
    if (id == null) {
      final active = await activeSplit();
      splitId = await into(splits).insert(
        SplitsCompanion.insert(name: name, isActive: Value(active == null)),
      );
    } else {
      splitId = id;
      await (update(splits)..where((s) => s.id.equals(id))).write(
        SplitsCompanion(name: Value(name)),
      );
      await (delete(splitDays)..where((d) => d.splitId.equals(id))).go();
    }
    for (var i = 0; i < days.length; i++) {
      await into(splitDays).insert(
        SplitDaysCompanion.insert(
          splitId: splitId,
          position: i,
          planId: Value(days[i]),
        ),
      );
    }
    return splitId;
  });

  Future<void> setActiveSplit(int id) => transaction(() async {
    await update(splits).write(const SplitsCompanion(isActive: Value(false)));
    await (update(splits)..where((s) => s.id.equals(id))).write(
      const SplitsCompanion(isActive: Value(true)),
    );
  });

  Future<void> deleteSplit(int id) => transaction(() async {
    await (delete(splitDays)..where((d) => d.splitId.equals(id))).go();
    await (delete(splits)..where((s) => s.id.equals(id))).go();
  });

  /// Every session done with a plan, oldest first.
  Future<List<PlanSession>> planSessions() async {
    final rows =
        await (select(workouts)
              ..where((w) => w.planId.isNotNull())
              ..orderBy([
                (w) => OrderingTerm.asc(w.startedAt),
                (w) => OrderingTerm.asc(w.id),
              ]))
            .get();
    return [for (final w in rows) (planId: w.planId!, date: w.startedAt)];
  }

  Future<void> _insertPlanExercises(int planId, List<int> exerciseIds) async {
    for (var i = 0; i < exerciseIds.length; i++) {
      await into(dayPlanExercises).insert(
        DayPlanExercisesCompanion.insert(
          planId: planId,
          exerciseId: exerciseIds[i],
          position: i,
        ),
      );
    }
  }

  Future<List<DayPlan>> allDayPlans() =>
      (select(dayPlans)..orderBy([(p) => OrderingTerm.asc(p.id)])).get();

  Future<List<Exercise>> exercisesOfPlan(int planId) async {
    final q =
        select(exercises).join([
            innerJoin(
              dayPlanExercises,
              dayPlanExercises.exerciseId.equalsExp(exercises.id),
            ),
          ])
          ..where(dayPlanExercises.planId.equals(planId))
          ..orderBy([OrderingTerm.asc(dayPlanExercises.position)]);
    return (await q.get()).map((r) => r.readTable(exercises)).toList();
  }

  Future<int> startWorkout(int planId, DateTime now) => into(
    workouts,
  ).insert(WorkoutsCompanion.insert(planId: Value(planId), startedAt: now));

  /// The latest session that started on the same calendar day as [day] and
  /// still has its plan, with how many sets it holds. Null if there is none.
  Future<({Workout workout, String planName, int sets})?> latestWorkoutOn(
    DateTime day,
  ) async {
    final from = DateTime(day.year, day.month, day.day);
    final to = DateTime(day.year, day.month, day.day + 1);
    final rows =
        await (select(workouts)
              ..where(
                (w) =>
                    w.planId.isNotNull() &
                    w.startedAt.isBiggerOrEqualValue(from) &
                    w.startedAt.isSmallerThanValue(to),
              )
              ..orderBy([(w) => OrderingTerm.desc(w.startedAt)])
              ..limit(1))
            .get();
    if (rows.isEmpty) return null;
    final w = rows.first;
    final plan = await (select(
      dayPlans,
    )..where((p) => p.id.equals(w.planId!))).getSingleOrNull();
    if (plan == null) return null;
    final sets = await (select(
      setEntries,
    )..where((s) => s.workoutId.equals(w.id))).get();
    return (workout: w, planName: plan.name, sets: sets.length);
  }

  /// Every set of a workout, in the order they were logged.
  Future<List<SetEntry>> setsOfWorkout(int workoutId) =>
      (select(setEntries)
            ..where((s) => s.workoutId.equals(workoutId))
            ..orderBy([(s) => OrderingTerm.asc(s.id)]))
          .get();

  Future<Workout> workoutById(int workoutId) =>
      (select(workouts)..where((w) => w.id.equals(workoutId))).getSingle();

  Future<void> finishWorkout(int workoutId, DateTime now) =>
      (update(workouts)..where((w) => w.id.equals(workoutId))).write(
        WorkoutsCompanion(endedAt: Value(now)),
      );

  Future<int> logSet(
    int workoutId,
    int exerciseId,
    double weightKg,
    int reps,
    DateTime now,
  ) => transaction(() async {
    // In one transaction, so two quick taps cannot get the same set number.
    final count =
        await (select(setEntries)..where(
              (s) =>
                  s.workoutId.equals(workoutId) &
                  s.exerciseId.equals(exerciseId),
            ))
            .get();
    return into(setEntries).insert(
      SetEntriesCompanion.insert(
        workoutId: workoutId,
        exerciseId: exerciseId,
        setIndex: count.length + 1,
        weightKg: weightKg,
        reps: reps,
        createdAt: now,
      ),
    );
  });

  Future<void> updateSet(int setId, double weightKg, int reps) =>
      (update(setEntries)..where((e) => e.id.equals(setId))).write(
        SetEntriesCompanion(weightKg: Value(weightKg), reps: Value(reps)),
      );

  /// Removes a set and renumbers the rest of that exercise in the workout.
  /// A workout left with no sets is removed too. Returns true if it was.
  Future<bool> deleteSet(int setId) => transaction(() async {
    final s = await (select(
      setEntries,
    )..where((e) => e.id.equals(setId))).getSingle();
    await (delete(setEntries)..where((e) => e.id.equals(setId))).go();
    final rest = await setsOf(s.workoutId, s.exerciseId);
    for (var i = 0; i < rest.length; i++) {
      if (rest[i].setIndex != i + 1) {
        await (update(setEntries)..where((e) => e.id.equals(rest[i].id))).write(
          SetEntriesCompanion(setIndex: Value(i + 1)),
        );
      }
    }
    final left = await (select(
      setEntries,
    )..where((e) => e.workoutId.equals(s.workoutId))).get();
    if (left.isNotEmpty) return false;
    await (delete(workouts)..where((w) => w.id.equals(s.workoutId))).go();
    return true;
  });

  Future<List<SetEntry>> setsOf(int workoutId, int exerciseId) =>
      (select(setEntries)
            ..where(
              (s) =>
                  s.workoutId.equals(workoutId) &
                  s.exerciseId.equals(exerciseId),
            )
            ..orderBy([(s) => OrderingTerm.asc(s.setIndex)]))
          .get();

  /// Sets of the latest workout before [before] that logged this exercise.
  Future<List<SetLog>> lastSessionSets(
    int exerciseId, {
    required int before,
  }) async {
    final current = await (select(
      workouts,
    )..where((w) => w.id.equals(before))).getSingle();
    return lastSessionSetsBefore(exerciseId, current.startedAt);
  }

  /// Sets of the latest workout that started before [time] and logged
  /// this exercise.
  Future<List<SetLog>> lastSessionSetsBefore(
    int exerciseId,
    DateTime time,
  ) async {
    final q =
        select(setEntries).join([
            innerJoin(workouts, workouts.id.equalsExp(setEntries.workoutId)),
          ])
          ..where(
            setEntries.exerciseId.equals(exerciseId) &
                workouts.startedAt.isSmallerThanValue(time),
          )
          ..orderBy([
            OrderingTerm.desc(workouts.startedAt),
            OrderingTerm.asc(setEntries.setIndex),
          ]);
    final rows = await q.get();
    if (rows.isEmpty) return [];
    final latest = rows.first.readTable(workouts).id;
    return rows.where((r) => r.readTable(workouts).id == latest).map((r) {
      final s = r.readTable(setEntries);
      return SetLog(s.weightKg, s.reps);
    }).toList();
  }

  /// Writes a full, consistent copy of the database to [path].
  /// An older file at that path is replaced.
  Future<void> exportTo(String path) async {
    final old = File(path);
    if (old.existsSync()) old.deleteSync();
    await customStatement('VACUUM INTO ?', [path]);
  }

  /// When each plan was last trained. Plans never trained are missing.
  Future<Map<int, DateTime>> lastTrainedByPlan() async {
    final rows =
        await (select(workouts)
              ..where((w) => w.planId.isNotNull())
              ..orderBy([(w) => OrderingTerm.asc(w.startedAt)]))
            .get();
    return {for (final w in rows) w.planId!: w.startedAt};
  }

  /// Every set logged in a workout that started on or after [start].
  Future<List<SetLog>> setsSince(DateTime start) async {
    final q = select(setEntries).join([
      innerJoin(workouts, workouts.id.equalsExp(setEntries.workoutId)),
    ])..where(workouts.startedAt.isBiggerOrEqualValue(start));
    return (await q.get()).map((r) {
      final s = r.readTable(setEntries);
      return SetLog(s.weightKg, s.reps);
    }).toList();
  }

  /// Every session, newest first, with its exercises in the order they were
  /// first logged and their sets in order.
  Future<List<WorkoutDetail>> history() async {
    final ws = await (select(
      workouts,
    )..orderBy([(w) => OrderingTerm.desc(w.startedAt)])).get();
    final planNames = {for (final p in await allDayPlans()) p.id: p.name};
    final byId = {for (final e in await catalogue()) e.id: e};
    final sets = await (select(
      setEntries,
    )..orderBy([(s) => OrderingTerm.asc(s.id)])).get();

    final perWorkout = <int, Map<int, List<SetEntry>>>{};
    for (final s in sets) {
      (perWorkout.putIfAbsent(s.workoutId, () => {})[s.exerciseId] ??= []).add(
        s,
      );
    }
    return [
      for (final w in ws)
        (
          workout: w,
          planName: planNames[w.planId],
          exercises: [
            for (final e in (perWorkout[w.id] ?? {}).entries)
              (
                exercise: byId[e.key]!,
                sets: e.value..sort((a, b) => a.setIndex.compareTo(b.setIndex)),
              ),
          ],
        ),
    ];
  }

  Future<void> deleteWorkout(int workoutId) => transaction(() async {
    await (delete(
      setEntries,
    )..where((s) => s.workoutId.equals(workoutId))).go();
    await (delete(workouts)..where((w) => w.id.equals(workoutId))).go();
  });

  /// Exercises that have at least one logged set, the most recently
  /// trained first.
  Future<List<Exercise>> loggedExercises() async {
    final q = select(exercises).join([
      innerJoin(setEntries, setEntries.exerciseId.equalsExp(exercises.id)),
      innerJoin(workouts, workouts.id.equalsExp(setEntries.workoutId)),
    ])..orderBy([OrderingTerm.desc(workouts.startedAt)]);
    final seen = <int>{};
    final out = <Exercise>[];
    for (final r in await q.get()) {
      final e = r.readTable(exercises);
      if (seen.add(e.id)) out.add(e);
    }
    return out;
  }

  /// The sets of one exercise per session, oldest session first.
  Future<List<({DateTime date, List<SetLog> sets})>> sessionsOf(
    int exerciseId,
  ) async {
    final q =
        select(setEntries).join([
            innerJoin(workouts, workouts.id.equalsExp(setEntries.workoutId)),
          ])
          ..where(setEntries.exerciseId.equals(exerciseId))
          ..orderBy([
            OrderingTerm.asc(workouts.startedAt),
            OrderingTerm.asc(workouts.id),
            OrderingTerm.asc(setEntries.setIndex),
          ]);
    final byWorkout = <int, ({DateTime date, List<SetLog> sets})>{};
    for (final r in await q.get()) {
      final w = r.readTable(workouts);
      final s = r.readTable(setEntries);
      byWorkout
          .putIfAbsent(w.id, () => (date: w.startedAt, sets: <SetLog>[]))
          .sets
          .add(SetLog(s.weightKg, s.reps));
    }
    return byWorkout.values.toList();
  }

  Future<List<DateTime>> workoutStartDates() async {
    final rows = await (select(
      workouts,
    )..orderBy([(w) => OrderingTerm.asc(w.startedAt)])).get();
    return rows.map((w) => w.startedAt).toList();
  }
}
