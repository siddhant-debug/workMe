import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/format.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Tools implements FileTools {
  _Tools(this.dir);

  final Directory dir;
  String? picked;

  @override
  Future<String> scratchFolder() async => dir.path;

  @override
  Future<String> documentsFolder() async => dir.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async => true;

  @override
  Future<String?> pickBackup() async => picked;
}

/// Bugs found in the code review of 23 Dec 2026.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late _Tools tools;
  late List<Exercise> all;
  late int plan;
  late DateTime now;

  setUp(() async {
    now = DateTime(2026, 12, 16, 18); // a Wednesday
    dir = Directory.systemTemp.createTempSync('tracker_review_');
    tools = _Tools(dir);
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    all = await db.catalogue();
    plan = await db.createPlan('Push', [all[0].id, all[1].id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    Duration gap = Duration.zero,
    Size size = const Size(1200, 6000),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
          tapGapProvider.overrideWithValue(gap),
          clockProvider.overrideWithValue(() => now),
          fileToolsProvider.overrideWithValue(tools),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  Future<List<SetEntry>> sets(WidgetTester t) async =>
      (await t.runAsync(() => db.select(db.setEntries).get()))!;

  group('double tap', () {
    const gap = Duration(milliseconds: 400);

    test('the app waits no longer than a double tap takes', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(tapGapProvider), gap);
    });

    testWidgets('on Log set saves one set', (t) async {
      await pump(t, WorkoutScreen(planId: plan), gap: gap);
      final button = find.textContaining(RegExp('^Log '));
      await t.tap(button);
      await t.tap(button);
      await settle(t);
      expect((await sets(t)).length, 1);

      // The first tap is done, but the second still comes too soon.
      now = now.add(const Duration(milliseconds: 300));
      expect(find.text('Set 2 of 3'), findsOneWidget);
      await t.tap(button);
      await settle(t);
      expect((await sets(t)).length, 1);

      now = now.add(const Duration(seconds: 2));
      await t.tap(button);
      await settle(t);
      expect((await sets(t)).length, 2);
    });

    testWidgets('on Update set does not log another set', (t) async {
      await pump(t, WorkoutScreen(planId: plan), gap: gap);
      final logButton = find.textContaining(RegExp('^Log '));
      await t.tap(logButton);
      await settle(t);
      now = now.add(const Duration(seconds: 5));
      await t.tap(find.byKey(const Key('set-1-row')));
      await settle(t);
      await t.tap(find.textContaining(RegExp('^Update to ')));
      await settle(t);
      expect(find.text('Set 2 of 3'), findsOneWidget);
      await t.tap(logButton);
      await settle(t);
      expect((await sets(t)).length, 1);
    });

    testWidgets('on the last set does not add another set', (t) async {
      await pump(t, WorkoutScreen(planId: plan), gap: gap);
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(seconds: 2));
        await t.tap(find.textContaining(RegExp('^Log ')));
        await settle(t);
      }
      // The second tap of a double tap lands on the finished panel.
      await t.tap(find.byKey(const Key('add-set')));
      await settle(t);
      expect(find.text('All 3 sets logged'), findsOneWidget);

      now = now.add(const Duration(seconds: 2));
      await t.tap(find.byKey(const Key('add-set')));
      await settle(t);
      expect(find.text('Set 4 of 4'), findsOneWidget);
    });

    testWidgets('on Cancel does not move to the next exercise', (t) async {
      await pump(t, WorkoutScreen(planId: plan), gap: gap);
      await t.tap(find.textContaining(RegExp('^Log ')));
      await settle(t);
      now = now.add(const Duration(seconds: 2));
      await t.tap(find.byKey(const Key('set-1-row')));
      await settle(t);
      await t.tap(find.text('Cancel'));
      await settle(t);
      await t.tap(find.byKey(const Key('next-link')));
      await settle(t);
      expect(find.text('Exercise 1 of 2'), findsOneWidget);

      now = now.add(const Duration(seconds: 2));
      await t.tap(find.byKey(const Key('next-link')));
      await settle(t);
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
    });
  });

  group('swap', () {
    Future<void> swap(WidgetTester t, Exercise e, {required bool plan}) async {
      await t.tap(find.byKey(const Key('exercise-menu')));
      await settle(t);
      await t.tap(find.text('Swap exercise'));
      await settle(t);
      if (plan) {
        await t.tap(find.byKey(const Key('swap-update-plan')));
        await settle(t);
      }
      await t.tap(find.byKey(Key('swap-${e.id}')));
      await settle(t);
    }

    Future<List<String>> inPlan(WidgetTester t) async => [
      for (final e in (await t.runAsync(() => db.exercisesOfPlan(plan)))!)
        e.name,
    ];

    testWidgets('for this workout only stays out of the plan when a later '
        'swap changes it', (t) async {
      await pump(t, WorkoutScreen(planId: plan));
      await swap(t, all[2], plan: false);
      await t.tap(find.textContaining('Next: '));
      await settle(t);
      await swap(t, all[3], plan: true);
      expect(await inPlan(t), [all[0].name, all[3].name]);
    });

    testWidgets('to an exercise the plan already has does not add it twice', (
      t,
    ) async {
      await pump(t, WorkoutScreen(planId: plan));
      await swap(t, all[2], plan: false);
      await t.tap(find.textContaining('Next: '));
      await settle(t);
      await swap(t, all[0], plan: true);
      expect(await inPlan(t), [all[0].name]);
    });
  });

  group('session length', () {
    final start = DateTime(2026, 12, 16, 9);

    test('leaves out the hours before it was continued', () {
      expect(
        sessionMinutes(start, DateTime(2026, 12, 16, 18, 20), [
          DateTime(2026, 12, 16, 9, 20),
          DateTime(2026, 12, 16, 9, 40),
          DateTime(2026, 12, 16, 18, 10),
        ]),
        50,
      );
    });

    test('keeps rests up to an hour, and is at least a minute', () {
      expect(sessionMinutes(start, DateTime(2026, 12, 16, 10), []), 60);
      expect(sessionMinutes(start, start, []), 1);
    });

    testWidgets('is what History shows', (t) async {
      await t.runAsync(() async {
        final w = await db.startWorkout(plan, start);
        await db.logSet(w, all[0].id, 60, 10, DateTime(2026, 12, 16, 9, 30));
        await db.logSet(w, all[0].id, 60, 10, DateTime(2026, 12, 16, 18, 10));
        await db.finishWorkout(w, DateTime(2026, 12, 16, 18, 20));
      });
      await pump(t, const Scaffold(body: HistoryView()));
      expect(find.text('Wed 16 Dec · 40 min'), findsOneWidget);
    });
  });

  testWidgets('Today shows the new day after a night in the background', (
    t,
  ) async {
    await t.runAsync(() async {
      final w = await db.startWorkout(plan, DateTime(2026, 12, 16, 9));
      await db.logSet(w, all[0].id, 60, 10, DateTime(2026, 12, 16, 9, 10));
    });
    await pump(t, const Shell(), size: const Size(600, 2000));
    expect(find.text('Wednesday, 16 December'), findsOneWidget);
    expect(find.byKey(const Key('continue-workout')), findsOneWidget);

    now = DateTime(2026, 12, 17, 8);
    for (final s in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(t);
    expect(find.text('Thursday, 17 December'), findsOneWidget);
    expect(find.byKey(const Key('continue-workout')), findsNothing);
  });

  testWidgets('the list and the exercise screen show the same 1RM, and the '
      'sets chart has whole numbers', (t) async {
    await t.runAsync(() async {
      final w = await db.startWorkout(plan, DateTime(2026, 12, 15));
      await db.logSet(w, all[0].id, 60, 10, now); // 1RM 80
      await db.logSet(w, all[0].id, 62.5, 5, now); // heavier, 1RM 73
    });
    await pump(t, const Scaffold(body: ProgressView()));
    expect(find.textContaining('1RM 80 kg'), findsOneWidget);
    await t.tap(find.byKey(Key('progress-row-${all[0].id}')));
    await settle(t);
    expect(find.text('80 kg'), findsOneWidget);

    await t.tap(find.byKey(const Key('metric-sets')));
    await settle(t);
    expect(find.text('2.0'), findsNothing);
    expect(find.text('2'), findsOneWidget);
    await t.tap(find.byKey(const Key('metric-sessions')));
    await settle(t);
    expect(find.text('0.5'), findsNothing);
  });

  group('restore', () {
    /// A file with one session, while this phone has three, all backed up.
    Future<void> restoreOlder(WidgetTester t) async {
      await t.runAsync(() async {
        Future<void> log(int day) async {
          final w = await db.startWorkout(plan, DateTime(2026, 12, day));
          await db.logSet(w, all[0].id, 60, 10, DateTime(2026, 12, day));
        }

        await log(1);
        tools.picked = '${dir.path}/older.sqlite';
        await db.exportTo(tools.picked!);
        await log(2);
        await log(3);
        await db.putSetting('lastBackupAt', '2026-12-03T20:00:00.000');
        await db.putSetting('sessionsAtBackup', '3');
      });
      await pump(t, const SettingsScreen());
      await t.tap(find.byKey(const Key('restore')));
      await settle(t);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await settle(t);
    }

    Future<int> sessions(WidgetTester t) async =>
        (await t.runAsync(db.workoutStartDates))!.length;

    testWidgets('counts new sessions from what was restored', (t) async {
      await restoreOlder(t);
      expect(await sessions(t), 1);
      expect(await t.runAsync(() => db.setting('sessionsAtBackup')), '1');
    });

    testWidgets('can be undone, and the undo can be undone', (t) async {
      await restoreOlder(t);
      for (final expected in [3, 1]) {
        await t.tap(find.byKey(const Key('restore-auto')));
        await settle(t);
        await t.tap(find.byKey(const Key('undo-restore')));
        await settle(t);
        await t.tap(find.byKey(const Key('restore-confirm')));
        await settle(t);
        expect(await sessions(t), expected);
      }
    });
  });

  group('typed weight', () {
    test('takes a dot or a comma, and nothing out of range', () {
      expect(parseKg('62.5'), 62.5);
      expect(parseKg(' 62,5 '), 62.5);
      expect(parseKg('0'), 0);
      for (final bad in ['', 'abc', '-5', '1001', '1.2.3', 'NaN']) {
        expect(parseKg(bad), isNull, reason: bad);
      }
    });

    testWidgets('fills the stepper, and is what gets logged', (t) async {
      await pump(t, WorkoutScreen(planId: plan));
      await t.tap(find.byKey(const Key('weight-value')));
      await settle(t);
      await t.enterText(find.byKey(const Key('weight-field')), 'x');
      await t.tap(find.byKey(const Key('weight-save')));
      await settle(t);
      expect(find.text('Enter a number from 0 to 1000.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('weight-field')), '61,25');
      await t.tap(find.byKey(const Key('weight-save')));
      await settle(t);
      await t.tap(find.textContaining(RegExp('^Log ')));
      await settle(t);
      expect((await sets(t)).single.weightKg, 61.25);
    });

    testWidgets('below one step goes down to 0', (t) async {
      await pump(t, WorkoutScreen(planId: plan));
      await t.tap(find.byKey(const Key('weight-value')));
      await settle(t);
      await t.enterText(find.byKey(const Key('weight-field')), '1');
      await t.tap(find.byKey(const Key('weight-save')));
      await settle(t);
      await t.tap(find.byTooltip('Weight down'));
      await t.pump();
      expect(
        t.widget<Text>(find.byKey(const Key('weight-value'))).data,
        '0',
      );
    });
  });
}
