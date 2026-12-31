import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/setup_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/floating_tab_bar.dart';
import 'package:tracker/ui/widgets/round_back_button.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

/// When setup shows, and what its answers change in the app.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Exercise bench;

  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    bench = (await db.catalogue()).firstWhere(
      (e) => e.name == 'Barbell bench press',
    );
  });
  tearDown(() => db.close());

  Finder key(String k) => find.byKey(Key(k));

  Future<int> plan() async {
    final plans = await db.allDayPlans();
    return plans.isEmpty
        ? db.createPlan('Push', [bench.id])
        : plans.first.id;
  }

  Future<int> session(DateTime at, List<int> reps, {double kg = 60}) async {
    final w = await db.startWorkout(await plan(), at);
    for (final r in reps) {
      await db.logSet(w, bench.id, kg, r, at);
    }
    await db.finishWorkout(w, at.add(const Duration(minutes: 40)));
    return w;
  }

  Future<void> training({
    int low = 8,
    int high = 10,
    int sets = 3,
    int goal = 5,
  }) async {
    await db.putSetting('repsLow', '$low');
    await db.putSetting('repsHigh', '$high');
    await db.putSetting('sets', '$sets');
    await db.putSetting('weeklyGoal', '$goal');
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await t.pumpAndSettle();
    }
  }

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    Size size = const Size(600, 3000),
    double text = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
          tapGapProvider.overrideWithValue(Duration.zero),
        ],
        child: home is TrackerApp
            ? home
            : MaterialApp(
                theme: buildTheme(),
                builder: (context, app) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(text)),
                  child: app!,
                ),
                home: home,
              ),
      ),
    );
    await settle(t);
  }

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.tap(key(k));
    await settle(t);
  }

  Widget today() => Scaffold(body: TodayView(onStart: () {}));

  group('first launch', () {
    testWidgets('a fresh install shows setup, and Skip leads to the plans', (
      t,
    ) async {
      await pump(t, const TrackerApp());
      expect(find.byType(SetupScreen), findsOneWidget);
      expect(find.byType(FloatingTabBar), findsNothing);
      await tap(t, 'setup-skip');
      await tap(t, 'setup-start');
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
      expect(key('today-first'), findsOneWidget);
      expect(t.widget<Text>(key('today-title')).data, 'Push Day');
      expect(await db.setting('setupDone'), 'on');

      // The next launch.
      await t.pumpWidget(const SizedBox());
      await pump(t, const TrackerApp());
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
    });

    testWidgets('all three steps lead to the app', (t) async {
      await pump(t, const TrackerApp());
      await tap(t, 'setup-next');
      await tap(t, 'setup-next2');
      await tap(t, 'plan-ul');
      await tap(t, 'setup-start');
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
      expect(t.widget<Text>(key('today-title')).data, 'Upper');
    });

    testWidgets('your own plan: the builder, then the app', (t) async {
      await pump(t, const TrackerApp());
      await tap(t, 'setup-skip');
      await tap(t, 'plan-own');
      await tap(t, 'setup-start');
      expect(find.byType(PlanBuilderScreen), findsOneWidget);
      Navigator.of(t.element(find.byType(PlanBuilderScreen))).pop();
      await settle(t);
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
      expect(key('today-no-plan'), findsOneWidget);
    });

    testWidgets('not once it is done', (t) async {
      await db.putSetting('setupDone', 'on');
      await pump(t, const TrackerApp());
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
    });

    testWidgets('never for someone with sessions', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [10]));
      await pump(t, const TrackerApp());
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.byType(FloatingTabBar), findsOneWidget);
    });

    testWidgets('not for someone who has built a plan: not a fresh install', (
      t,
    ) async {
      await t.runAsync(plan);
      await pump(t, const TrackerApp());
      expect(find.byType(SetupScreen), findsNothing);
    });
  });

  testWidgets('Settings opens setup with the saved values', (t) async {
    await db.putSetting('name', 'Sid');
    await db.putSetting('setupDone', 'on');
    await training(low: 6, high: 12, sets: 2, goal: 4);
    await pump(t, const SettingsScreen(), size: const Size(1200, 3000));
    expect(find.text('You and your training'), findsOneWidget);
    await tap(t, 'settings-setup');
    expect(find.byType(SetupScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Sid'), findsOneWidget);
    await tap(t, 'setup-next');
    expect(
      t.widget<Text>(key('setup-rule')).data,
      contains('Do 2 sets of 12'),
    );
    await tap(t, 'goal-minus');
    await tap(t, 'setup-next2');
    // Steps 1 and 2 only: no plans here, and none are made.
    expect(find.byType(SetupScreen), findsNothing);
    expect(key('plan-ppl'), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(await db.setting('weeklyGoal'), '3');
    expect(await db.allDayPlans(), isEmpty);
  });

  testWidgets('a change from Settings shows on Today', (t) async {
    await db.putSetting('setupDone', 'on');
    await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [10]));
    await pump(t, today());
    expect(find.text('0 of 5'), findsOneWidget);
    await tap(t, 'settings-button');
    await tap(t, 'settings-setup');
    await t.enterText(
      find.descendant(
        of: key('setup-name'),
        matching: find.byType(EditableText),
        matchRoot: true,
      ),
      'Sid',
    );
    await tap(t, 'setup-next');
    await tap(t, 'goal-minus');
    await tap(t, 'setup-next2');
    await t.tap(find.byType(RoundBackButton));
    await settle(t);
    expect(find.text('0 of 4'), findsOneWidget);
    expect(find.textContaining('Hi Sid'), findsOneWidget);
  });

  group('greeting', () {
    testWidgets('with a name', (t) async {
      await db.putSetting('name', 'Sid');
      await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [10]));
      await pump(t, today());
      expect(find.textContaining('Hi Sid'), findsOneWidget);
      expect(find.textContaining('Wednesday, 16 December'), findsOneWidget);
    });

    testWidgets('without a name the date is as before', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [10]));
      await pump(t, today());
      expect(find.text('Wednesday, 16 December'), findsOneWidget);
      expect(find.textContaining('Hi '), findsNothing);
    });

    for (final text in textScales) {
      testWidgets('a long name fits a small iPhone at $text', (t) async {
        await db.putSetting('name', 'W' * 20);
        await training(goal: 7);
        await t.runAsync(() => session(DateTime(2026, 12, 14, 9), [10]));
        await pump(t, today(), size: const Size(320, 568), text: text);
        expect(t.takeException(), isNull);
        final hi = find.textContaining('Hi ${'W' * 20}');
        expect(hi, findsOneWidget);
        expectInside(t, hi, const Size(320, 568));
        expectInside(t, key('settings-button'), const Size(320, 568));
      });
    }
  });

  group('workouts a week', () {
    for (final goal in [2, 7]) {
      testWidgets('goal $goal: blocks, "of $goal" and the streak line', (
        t,
      ) async {
        await training(goal: goal);
        await t.runAsync(() => session(DateTime(2026, 12, 14, 9), [10]));
        await pump(t, today());
        for (var n = 1; n <= goal; n++) {
          expect(key('week-block-$n'), findsOneWidget);
        }
        expect(key('week-block-${goal + 1}'), findsNothing);
        expect(find.text('1 of $goal'), findsOneWidget);
        expect(
          find.bySemanticsLabel('1 of $goal workouts this week'),
          findsOneWidget,
        );
        expect(
          find.text('$goal workouts this week starts a streak'),
          findsOneWidget,
        );
      });
    }

    testWidgets('blocks are shorter above 5', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [10]));
      await pump(t, today());
      expect(t.getSize(key('week-block-1')).height, 18);
      await t.pumpWidget(const SizedBox());
      await training(goal: 7);
      await pump(t, today());
      expect(t.getSize(key('week-block-1')).height, lessThan(18));
    });

    testWidgets('reached and passed, with a goal of 2', (t) async {
      await training(goal: 2);
      await t.runAsync(() async {
        await session(DateTime(2026, 12, 14, 9), [10]);
        await session(DateTime(2026, 12, 15, 9), [10]);
      });
      await pump(t, today());
      expect(
        find.bySemanticsLabel('2 of 2 workouts this week'),
        findsOneWidget,
      );
      expect(find.text('1 week in a row'), findsOneWidget);
      expect(find.text('2 days trained'), findsOneWidget);

      await t.pumpWidget(const SizedBox());
      await t.runAsync(() => session(DateTime(2026, 12, 16, 9), [10]));
      await pump(t, today());
      expect(key('week-headline'), findsOneWidget);
      expect(find.bySemanticsLabel('3 workouts this week'), findsOneWidget);
    });
  });

  group('rep range and sets', () {
    testWidgets('Today\'s target goes back to the low end', (t) async {
      await training(low: 6, high: 12);
      await t.runAsync(
        () => session(DateTime(2026, 12, 14, 9), [12, 12, 12]),
      );
      // A session of another day, so the card shows targets.
      await pump(t, today());
      expect(find.text('62.5×6'), findsOneWidget);
    });

    testWidgets('a new exercise starts at the low end, with that many rows', (
      t,
    ) async {
      await training(low: 6, high: 12, sets: 5);
      final id = (await t.runAsync(plan))!;
      await pump(t, WorkoutScreen(planId: id));
      expect(t.widget<Text>(key('reps-value')).data, '6');
      expect(key('set-5-row'), findsOneWidget);
      expect(key('set-6-row'), findsNothing);
    });

    testWidgets('one set gives one row', (t) async {
      await training(sets: 1);
      final id = (await t.runAsync(plan))!;
      await pump(t, WorkoutScreen(planId: id));
      expect(key('set-1-row'), findsOneWidget);
      expect(key('set-2-row'), findsNothing);
    });

    testWidgets('the workout target follows them', (t) async {
      await training(low: 6, high: 12, sets: 2);
      await t.runAsync(() => session(DateTime(2026, 12, 10, 9), [12, 12]));
      await pump(t, WorkoutScreen(planId: (await t.runAsync(plan))!));
      expect(t.widget<Text>(key('weight-value')).data, '62.5');
      expect(t.widget<Text>(key('reps-value')).data, '6');
    });

    testWidgets('a continued workout skips an exercise with its sets done', (
      t,
    ) async {
      await training(sets: 2);
      final row = (await db.catalogue()).firstWhere((e) => e.id != bench.id);
      final id = await db.createPlan('Push', [bench.id, row.id]);
      final w = await db.startWorkout(id, now);
      await db.logSet(w, bench.id, 40, 10, now);
      await db.logSet(w, bench.id, 40, 10, now);
      await pump(t, WorkoutScreen(planId: id, resumeWorkoutId: w));
      expect(find.text('Exercise 2 of 2'), findsOneWidget);
    });

    Future<void> openDetail(WidgetTester t) async {
      await pump(t, const Scaffold(body: ProgressView()));
      await tap(t, 'progress-row-${bench.id}');
    }

    testWidgets('progress: the hint when the weight goes up', (t) async {
      await training(low: 6, high: 12, sets: 2);
      await t.runAsync(
        () => session(DateTime(2026, 12, 11, 9), [12, 12], kg: 50),
      );
      await openDetail(t);
      expect(find.text('52.5 kg × 6'), findsOneWidget);
      expect(
        find.text('You hit 2 × 12 at 50 kg. Add 2.5 kg and restart at 6 reps.'),
        findsOneWidget,
      );
    });

    testWidgets('progress: the hint when the weight stays', (t) async {
      await training(low: 6, high: 12, sets: 2);
      await t.runAsync(
        () => session(DateTime(2026, 12, 11, 9), [12, 11], kg: 50),
      );
      await openDetail(t);
      expect(
        find.text('Keep 50 kg and aim for 12 reps on every set.'),
        findsOneWidget,
      );
    });

    testWidgets('progress: a single rep count, not reached yet', (t) async {
      await training(low: 10, high: 10);
      await t.runAsync(
        () => session(DateTime(2026, 12, 11, 9), [10, 9, 8], kg: 50),
      );
      await openDetail(t);
      expect(
        find.text('Keep 50 kg and aim for 10 reps on every set.'),
        findsOneWidget,
      );
    });
  });

  test('the first launch image is plain near-black, with nothing on it', () {
    final storyboard = File(
      'ios/Runner/Base.lproj/LaunchScreen.storyboard',
    ).readAsStringSync();
    expect(storyboard, isNot(contains('<label')));
    expect(storyboard, isNot(contains('<imageView')));
    expect(storyboard, isNot(contains('<image ')));
    final colour = RegExp(
      r'<color key="backgroundColor"[^>]*>',
    ).firstMatch(storyboard)!.group(0)!;
    // #0E0E0E
    for (final part in ['red', 'green', 'blue']) {
      final value = RegExp(' $part="([0-9.]+)"').firstMatch(colour)!.group(1)!;
      expect(double.parse(value), closeTo(14 / 255, 0.003), reason: part);
    }
  });
}
