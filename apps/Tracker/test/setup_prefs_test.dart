import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/state/providers.dart';

/// Where the setup answers are kept, and what Today works out from them.
void main() {
  late AppDatabase db;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
  });
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWith((ref) => db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  /// A push session with these reps at 60 kg.
  Future<void> session(DateTime at, List<int> reps) async {
    final ex = (await db.catalogue()).first;
    final plans = await db.allDayPlans();
    final plan = plans.isEmpty
        ? await db.createPlan('Push', [ex.id])
        : plans.first.id;
    final w = await db.startWorkout(plan, at);
    for (final r in reps) {
      await db.logSet(w, ex.id, 60, r, at);
    }
  }

  Future<TodayStats> stats(ProviderContainer c) {
    c.listen(todayStatsProvider, (_, _) {});
    return c.read(todayStatsProvider.future);
  }

  test('the defaults', () {
    const p = AppPrefs();
    expect(p.name, '');
    expect(p.age, isNull);
    expect(p.weightKg, isNull);
    expect((p.repsLow, p.repsHigh, p.sets), (8, 10, 3));
    expect(p.weeklyGoal, 5);
    expect(p.setupDone, isFalse);
  });

  test('an empty database loads the defaults', () async {
    final p = await container().read(prefsProvider.future);
    expect(p.name, '');
    expect(p.age, isNull);
    expect(p.weightKg, isNull);
    expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (8, 10, 3, 5));
    expect(p.setupDone, isFalse);
  });

  test('the profile and training are saved and loaded', () async {
    final first = container();
    await first.read(prefsProvider.future);
    final n = first.read(prefsProvider.notifier);
    await n.saveProfile(name: 'Sid', age: 25, weightKg: 72.5);
    await n.saveTraining(repsLow: 6, repsHigh: 12, sets: 2, weeklyGoal: 4);
    await n.finishSetup();

    for (final p in [
      first.read(prefsProvider).value!,
      await container().read(prefsProvider.future),
    ]) {
      expect((p.name, p.age, p.weightKg), ('Sid', 25, 72.5));
      expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (6, 12, 2, 4));
      expect(p.setupDone, isTrue);
    }
    expect(await db.setting('name'), 'Sid');
    expect(await db.setting('age'), '25');
    expect(double.parse((await db.setting('weightKg'))!), 72.5);
    expect(await db.setting('repsLow'), '6');
    expect(await db.setting('repsHigh'), '12');
    expect(await db.setting('sets'), '2');
    expect(await db.setting('weeklyGoal'), '4');
    expect(await db.setting('setupDone'), 'on');
  });

  test('an age and weight taken out again stay out', () async {
    final c = container();
    await c.read(prefsProvider.future);
    final n = c.read(prefsProvider.notifier);
    await n.saveProfile(name: 'Sid', age: 25, weightKg: 72.5);
    await n.saveProfile(name: '');
    for (final p in [
      c.read(prefsProvider).value!,
      await container().read(prefsProvider.future),
    ]) {
      expect((p.name, p.age, p.weightKg), ('', null, null));
    }
  });

  test('saving the answers keeps the other settings', () async {
    final c = container();
    await c.read(prefsProvider.future);
    final n = c.read(prefsProvider.notifier);
    await n.setRestTimer(false);
    await n.saveTraining(repsLow: 6, repsHigh: 12, sets: 2, weeklyGoal: 4);
    await n.saveProfile(name: 'Sid');
    await n.setKeepAwake(true);
    final p = c.read(prefsProvider).value!;
    expect((p.restTimer, p.keepAwake), (false, true));
    expect((p.name, p.repsLow, p.weeklyGoal), ('Sid', 6, 4));
  });

  test('Today with the defaults gives the targets of before', () async {
    await session(DateTime(2026, 12, 14, 9), [10, 10, 10]);
    final s = await stats(container());
    final t = s.next!.rows.single.target!;
    final expected = nextTarget(s.next!.rows.single.last, step: 2.5)!;
    expect((t.weightKg, t.reps), (expected.weightKg, expected.reps));
    expect((t.weightKg, t.reps), (62.5, 8));
  });

  test('targets, share and streak follow the saved values', () async {
    await session(DateTime(2026, 12, 7, 9), [10]);
    await session(DateTime(2026, 12, 8, 9), [10]);
    await session(DateTime(2026, 12, 14, 9), [12, 12]);
    await session(DateTime(2026, 12, 15, 9), [12, 12, 5, 6]);

    final c = container();
    final before = await stats(c);
    expect(before.streak, 0);
    expect(before.shareAtLeast8, closeTo(4 / 6, 1e-9));

    final n = c.read(prefsProvider.notifier);
    await c.read(prefsProvider.future);
    await n.saveTraining(repsLow: 6, repsHigh: 12, sets: 2, weeklyGoal: 2);

    // Worked out again without anyone asking.
    final after = await c.read(todayStatsProvider.future);
    final t = after.next!.rows.single.target!;
    expect((t.weightKg, t.reps), (62.5, 6));
    expect(after.shareAtLeast8, closeTo(5 / 6, 1e-9));
    expect(after.streak, 2);
    expect(after.streakDays, 4);
  });
}
