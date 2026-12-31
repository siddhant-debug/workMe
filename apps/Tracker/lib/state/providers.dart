import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auto_backup.dart';
import '../data/file_tools.dart';
import '../db/connection.dart';
import '../db/database.dart';
import '../logic/backup.dart';
import '../logic/plan_tabs.dart';
import '../logic/split.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';

// No silent retries: a file that will not open is shown at once, with a way
// out.
final databaseProvider = FutureProvider<AppDatabase>((ref) async {
  final db = await openAppDatabase();
  ref.onDispose(db.close);
  return db;
}, retry: (_, _) => null);

final catalogueProvider = FutureProvider<List<Exercise>>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return db.catalogue();
});

/// Settings of this phone, kept in the database.
class AppPrefs {
  const AppPrefs({
    this.restTimer = true,
    this.backupReminder = true,
    this.autoBackup = true,
    this.keepAwake = false,
    this.lastBackupAt,
    this.sessionsAtBackup = 0,
    this.name = '',
    this.age,
    this.weightKg,
    this.repsLow = minReps,
    this.repsHigh = topReps,
    this.sets = requiredSets,
    this.weeklyGoal = weeklySessionGoal,
    this.setupDone = false,
  });

  /// The answers of setup. Empty or null when not given.
  final String name;
  final int? age;
  final double? weightKg;

  /// The rep range, sets per exercise and workouts a week.
  final int repsLow;
  final int repsHigh;
  final int sets;
  final int weeklyGoal;
  final bool setupDone;

  /// The next target of an exercise, with this range and number of sets.
  Target? target(List<SetLog> last, double step) => nextTarget(
    last,
    step: step,
    repsLow: repsLow,
    repsHigh: repsHigh,
    sets: sets,
  );

  /// Show the rest count-up on the workout screen.
  final bool restTimer;

  /// Show the "back up your data" note on Today when it is due.
  final bool backupReminder;

  /// Save a copy inside the app after each finished workout.
  final bool autoBackup;

  /// Keep the screen on while the workout screen is open.
  final bool keepAwake;
  final DateTime? lastBackupAt;

  /// How many sessions existed when the last backup was made.
  final int sessionsAtBackup;

  AppPrefs copyWith({
    bool? restTimer,
    bool? backupReminder,
    bool? autoBackup,
    bool? keepAwake,
    DateTime? lastBackupAt,
    int? sessionsAtBackup,
    String? name,
    // Functions, so that an age or weight can be taken out again.
    int? Function()? age,
    double? Function()? weightKg,
    int? repsLow,
    int? repsHigh,
    int? sets,
    int? weeklyGoal,
    bool? setupDone,
  }) => AppPrefs(
    name: name ?? this.name,
    age: age == null ? this.age : age(),
    weightKg: weightKg == null ? this.weightKg : weightKg(),
    repsLow: repsLow ?? this.repsLow,
    repsHigh: repsHigh ?? this.repsHigh,
    sets: sets ?? this.sets,
    weeklyGoal: weeklyGoal ?? this.weeklyGoal,
    setupDone: setupDone ?? this.setupDone,
    restTimer: restTimer ?? this.restTimer,
    backupReminder: backupReminder ?? this.backupReminder,
    autoBackup: autoBackup ?? this.autoBackup,
    keepAwake: keepAwake ?? this.keepAwake,
    lastBackupAt: lastBackupAt ?? this.lastBackupAt,
    sessionsAtBackup: sessionsAtBackup ?? this.sessionsAtBackup,
  );
}

class PrefsNotifier extends AsyncNotifier<AppPrefs> {
  @override
  Future<AppPrefs> build() async {
    final db = await ref.watch(databaseProvider.future);
    final last = await db.setting('lastBackupAt');
    Future<int?> number(String key) async =>
        int.tryParse(await db.setting(key) ?? '');
    return AppPrefs(
      name: await db.setting('name') ?? '',
      age: await number('age'),
      weightKg: double.tryParse(await db.setting('weightKg') ?? ''),
      repsLow: await number('repsLow') ?? minReps,
      repsHigh: await number('repsHigh') ?? topReps,
      sets: await number('sets') ?? requiredSets,
      weeklyGoal: await number('weeklyGoal') ?? weeklySessionGoal,
      setupDone: await db.setting('setupDone') == 'on',
      restTimer: await db.setting('restTimer') != 'off',
      backupReminder: await db.setting('backupReminder') != 'off',
      autoBackup: await db.setting('autoBackup') != 'off',
      keepAwake: await db.setting('keepAwake') == 'on',
      lastBackupAt: last == null ? null : DateTime.tryParse(last),
      sessionsAtBackup:
          int.tryParse(await db.setting('sessionsAtBackup') ?? '') ?? 0,
    );
  }

  Future<void> saveProfile({
    required String name,
    int? age,
    double? weightKg,
  }) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('name', name);
    await db.putSetting('age', '${age ?? ''}');
    await db.putSetting('weightKg', '${weightKg ?? ''}');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(
        name: name,
        age: () => age,
        weightKg: () => weightKg,
      ),
    );
  }

  Future<void> saveTraining({
    required int repsLow,
    required int repsHigh,
    required int sets,
    required int weeklyGoal,
  }) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('repsLow', '$repsLow');
    await db.putSetting('repsHigh', '$repsHigh');
    await db.putSetting('sets', '$sets');
    await db.putSetting('weeklyGoal', '$weeklyGoal');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(
        repsLow: repsLow,
        repsHigh: repsHigh,
        sets: sets,
        weeklyGoal: weeklyGoal,
      ),
    );
  }

  Future<void> finishSetup() async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('setupDone', 'on');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(setupDone: true),
    );
  }

  Future<void> setRestTimer(bool on) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('restTimer', on ? 'on' : 'off');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(restTimer: on),
    );
  }

  Future<void> setBackupReminder(bool on) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('backupReminder', on ? 'on' : 'off');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(backupReminder: on),
    );
  }

  Future<void> setKeepAwake(bool on) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('keepAwake', on ? 'on' : 'off');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(keepAwake: on),
    );
  }

  Future<void> setAutoBackup(bool on) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('autoBackup', on ? 'on' : 'off');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(autoBackup: on),
    );
  }

  /// Notes that a backup was just made, with [sessions] sessions in it.
  Future<void> markBackedUp(DateTime at, int sessions) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('lastBackupAt', at.toIso8601String());
    await db.putSetting('sessionsAtBackup', '$sessions');
    state = AsyncData(
      (state.value ?? const AppPrefs()).copyWith(
        lastBackupAt: at,
        sessionsAtBackup: sessions,
      ),
    );
  }

  /// After a restore that left [sessions] sessions: with fewer than at the
  /// last backup, new ones must count as new from here on.
  Future<void> restoredTo(int sessions) async {
    final now = await future;
    if (sessions >= now.sessionsAtBackup) return;
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('sessionsAtBackup', '$sessions');
    state = AsyncData(now.copyWith(sessionsAtBackup: sessions));
  }
}

final prefsProvider = AsyncNotifierProvider<PrefsNotifier, AppPrefs>(
  PrefsNotifier.new,
);

/// The id of the chosen colour theme, as stored. An unknown one is the
/// default's to the palette (`Tokens.use`).
class ThemeNotifier extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    final db = await ref.watch(databaseProvider.future);
    return await db.setting('theme') ?? 'ultraviolet';
  }

  Future<void> choose(String id) async {
    final db = await ref.read(databaseProvider.future);
    await db.putSetting('theme', id);
    state = AsyncData(id);
  }
}

// No retry: without a database the app shows its own error screen.
final themeProvider = AsyncNotifierProvider<ThemeNotifier, String>(
  ThemeNotifier.new,
  retry: (_, _) => null,
);

/// The day of the newest automatic copy, or null if there is none.
final autoCopyDayProvider = FutureProvider.autoDispose<DateTime?>((ref) async {
  final docs = await ref.watch(fileToolsProvider).documentsFolder();
  final files = listAutoBackups(docs);
  return files.isEmpty ? null : autoBackupDay(files.first);
});

/// Whether the data is backed up. Re-reads when Today's numbers do, which is
/// whenever a session is logged, edited or deleted.
final backupStatusProvider = FutureProvider.autoDispose<BackupStatus>((
  ref,
) async {
  final prefs = await ref.watch(prefsProvider.future);
  await ref.watch(todayStatsProvider.future);
  final db = await ref.watch(databaseProvider.future);
  final now = ref.watch(clockProvider)();
  return backupStatus(
    lastBackupAt: prefs.lastBackupAt,
    sessionsAtBackup: prefs.sessionsAtBackup,
    sessionsNow: (await db.workoutStartDates()).length,
    now: now,
  );
});

/// The workout timers. Tests turn them off: a ticking timer keeps a test
/// from ever settling.
final timersEnabledProvider = Provider<bool>((ref) => true);

/// How soon after a tap on Log, Update, Delete or Cancel the next tap counts.
/// Anything faster is a double tap. Zero where the timers are off (tests).
final tapGapProvider = Provider<Duration>(
  (ref) => ref.watch(timersEnabledProvider)
      ? const Duration(milliseconds: 400)
      : Duration.zero,
);

/// The animated loading screen.
final splashEnabledProvider = Provider<bool>(
  (ref) => ref.watch(timersEnabledProvider),
);

/// True on a fresh install: setup not done, no plan and no session. Read once,
/// so that deleting everything later does not bring setup back.
final firstLaunchProvider = FutureProvider<bool>((ref) async {
  final db = await ref.watch(databaseProvider.future);
  return await db.setting('setupDone') != 'on' &&
      (await db.allDayPlans()).isEmpty &&
      (await db.workoutStartDates()).isEmpty;
}, retry: (_, _) => null);

/// The current time. Tests replace it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

typedef TodayRow = ({
  String name,
  bool bodyweight,
  List<SetLog> last,
  Target? target,
});
typedef TodayPlan = ({DayPlan plan, List<TodayRow> rows});

/// The active split as Today shows it. [current] and [upNext] are positions in
/// [TodayStats.days].
typedef TodaySplit = ({String name, int current, int upNext, bool rest});

/// One day that can be picked on Today.
typedef TodayDay = ({int planId, String name});

/// The latest session of today. [finished] is false when it was cut short,
/// for example because the app was closed.
typedef TodaySession = ({
  int workoutId,
  int planId,
  String planName,
  int sets,
  double volume,
  bool finished,
});

typedef SplitSummary = ({
  Split split,
  List<int?> days, // plan ids, null for rest
  List<String?> names, // plan names, null for rest
});

final splitsProvider = FutureProvider.autoDispose<List<SplitSummary>>((
  ref,
) async {
  final db = await ref.watch(databaseProvider.future);
  final names = {for (final p in await db.allDayPlans()) p.id: p.name};
  final out = <SplitSummary>[];
  for (final s in await db.allSplits()) {
    final days = await db.daysOfSplit(s.id);
    out.add((split: s, days: days, names: [for (final d in days) names[d]]));
  }
  return out;
});

typedef TodayStats = ({
  TodaySplit? split, // null when no split is active or it has no plan day
  List<TodayDay?> days, // the split's days, null for rest; else every plan
  TodaySession? session, // null when nothing was logged today
  Set<int> done, // places of [days] trained this week
  Set<DateTime> trainedDays, // every day with a workout, at midnight
  int sessionsThisWeek,
  double volume, // kg lifted this week
  double? shareAtLeast8, // null when no sets this week
  int streak,
  int streakDays, // days trained since the streak began
  List<bool> recentWeeks, // goal reached, oldest first, this week last
  TodayPlan? next, // null when there are no plans
  int goal, // workouts a week
  int repsLow,
});

/// The plan with its targets, from the last session of each exercise.
Future<TodayPlan> _withTargets(
  AppDatabase db,
  DayPlan plan,
  DateTime now,
  AppPrefs prefs,
) async {
  final rows = <TodayRow>[];
  for (final e in await db.exercisesOfPlan(plan.id)) {
    final last = await db.lastSessionSetsBefore(e.id, now);
    rows.add((
      name: e.name,
      bodyweight: e.equipment == 'Bodyweight',
      last: last,
      target: prefs.target(last, stepForEquipment(e.equipment)),
    ));
  }
  return (plan: plan, rows: rows);
}

/// The plan picked on Today instead of the suggested one. Re-reads when
/// Today's numbers do. Null when the plan is gone.
final pickedPlanProvider = FutureProvider.autoDispose.family<TodayPlan?, int>((
  ref,
  planId,
) async {
  final saved = ref.watch(prefsProvider.future);
  await ref.watch(todayStatsProvider.future);
  final db = await ref.watch(databaseProvider.future);
  final now = ref.watch(clockProvider)();
  final prefs = await saved;
  for (final p in await db.allDayPlans()) {
    if (p.id == planId) return _withTargets(db, p, now, prefs);
  }
  return null;
});

final todayStatsProvider = FutureProvider.autoDispose<TodayStats>((ref) async {
  final saved = ref.watch(prefsProvider.future);
  final db = await ref.watch(databaseProvider.future);
  final prefs = await saved;
  final repsLow = prefs.repsLow;
  final goal = prefs.weeklyGoal;
  final now = ref.watch(clockProvider)();
  final start = weekStart(now);
  final dates = await db.workoutStartDates();
  final thisWeek = dates.where((d) => !d.isBefore(start)).toList();
  final sets = await db.setsSince(start);

  // The active split decides. With none, suggest the plan trained longest
  // ago, a plan never trained first.
  TodayPlan? next;
  TodaySplit? split;
  final plans = await db.allDayPlans();
  final history = await db.planSessions();
  var choices = <TodayDay?>[
    for (final p in plans) (planId: p.id, name: p.name),
  ];
  if (plans.isNotEmpty) {
    DayPlan? fromSplit;
    final active = await db.activeSplit();
    if (active != null) {
      final days = await db.daysOfSplit(active.id);
      final at = nextInSplit(days, history, now);
      if (at != null) {
        fromSplit = plans.firstWhere((p) => p.id == days[at.upNext]);
        final names = {for (final p in plans) p.id: p.name};
        choices = [
          for (final d in days) d == null ? null : (planId: d, name: names[d]!),
        ];
        split = (
          name: active.name,
          current: at.current,
          upNext: at.upNext,
          rest: at.rest,
        );
      }
    }
    final trained = await db.lastTrainedByPlan();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0);
    final pick =
        fromSplit ??
        plans.reduce(
          (a, b) =>
              (trained[b.id] ?? epoch).isBefore(trained[a.id] ?? epoch) ? b : a,
        );
    next = await _withTargets(db, pick, now, prefs);
  }

  TodaySession? session;
  final latest = await db.latestWorkoutOn(now);
  if (latest != null) {
    final w = latest.workout;
    session = (
      workoutId: w.id,
      planId: w.planId!,
      planName: latest.planName,
      sets: latest.sets,
      volume: volumeKg([
        for (final s in await db.setsOfWorkout(w.id))
          SetLog(s.weightKg, s.reps),
      ]),
      finished: w.endedAt != null,
    );
  }

  // A workout of today gets its tick only once it is finished.
  final today = DateTime(now.year, now.month, now.day);
  final open = {
    for (final w in await db.select(db.workouts).get())
      if (w.endedAt == null && !w.startedAt.isBefore(today))
        (w.planId, w.startedAt),
  };
  final done = doneThisWeek(
    [for (final d in choices) d?.planId],
    [
      for (final s in history)
        if (!open.contains((s.planId, s.date))) s,
    ],
    now,
  );

  return (
    split: split,
    days: choices,
    session: session,
    done: done,
    trainedDays: {for (final d in dates) DateTime(d.year, d.month, d.day)},
    sessionsThisWeek: thisWeek.length,
    volume: volumeKg(sets),
    shareAtLeast8: sets.isEmpty
        ? null
        : shareOfSetsAtLeast8(sets, reps: repsLow),
    streak: weekStreak(dates, now, goal: goal),
    streakDays: streakDays(dates, now, goal: goal),
    recentWeeks: recentWeeks(dates, now, goal: goal),
    next: next,
    goal: goal,
    repsLow: repsLow,
  );
});

typedef PlanSummary = ({
  DayPlan plan,
  int count,
  List<String> names, // exercise names, in plan order
  DateTime? lastTrained,
});

final plansProvider = FutureProvider.autoDispose<List<PlanSummary>>((
  ref,
) async {
  final db = await ref.watch(databaseProvider.future);
  final plans = await db.allDayPlans();
  final trained = await db.lastTrainedByPlan();
  final out = <PlanSummary>[];
  for (final p in plans) {
    final names = [for (final e in await db.exercisesOfPlan(p.id)) e.name];
    out.add((
      plan: p,
      count: names.length,
      names: names,
      lastTrained: trained[p.id],
    ));
  }
  return out;
});

final historyProvider = FutureProvider.autoDispose<List<WorkoutDetail>>((
  ref,
) async {
  final db = await ref.watch(databaseProvider.future);
  return db.history();
});

/// The user's plans as the tabs of Progress and History.
final planTabsProvider = FutureProvider.autoDispose<List<PlanTab>>((ref) async {
  final history = await ref.watch(historyProvider.future);
  final db = await ref.watch(databaseProvider.future);
  final plans = await db.allDayPlans();
  final active = await db.activeSplit();
  return planTabs(
    plans: [for (final p in plans) (id: p.id, name: p.name)],
    splitDays: active == null ? const [] : await db.daysOfSplit(active.id),
    planExercises: {
      for (final p in plans)
        p.id: [for (final e in await db.exercisesOfPlan(p.id)) e.id],
    },
    sessions: [
      for (final w in history)
        (
          planId: w.workout.planId,
          exerciseIds: [for (final e in w.exercises) e.exercise.id],
        ),
    ],
  );
});

final loggedExercisesProvider = FutureProvider.autoDispose<List<Exercise>>((
  ref,
) async {
  final db = await ref.watch(databaseProvider.future);
  return db.loggedExercises();
});

typedef ExerciseSession = ({DateTime date, List<SetLog> sets});

/// One logged exercise with all its sessions, oldest first.
typedef ExerciseProgress = ({
  Exercise exercise,
  List<ExerciseSession> sessions,
});

/// Every exercise that has a logged set, most recently trained first, with
/// its sessions. The Progress list is built from this.
final progressOverviewProvider =
    FutureProvider.autoDispose<List<ExerciseProgress>>((ref) async {
      final db = await ref.watch(databaseProvider.future);
      final out = <ExerciseProgress>[];
      for (final e in await db.loggedExercises()) {
        out.add((exercise: e, sessions: await db.sessionsOf(e.id)));
      }
      return out;
    });

final exerciseSessionsProvider = FutureProvider.autoDispose
    .family<List<ExerciseSession>, int>((ref, exerciseId) async {
      final db = await ref.watch(databaseProvider.future);
      return db.sessionsOf(exerciseId);
    });
