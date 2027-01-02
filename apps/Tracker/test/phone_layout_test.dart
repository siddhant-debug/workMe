// New screens at the size of an iPhone 13 (390 x 844), also with large text.
// A layout overflow fails these tests.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/main.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/custom_exercise_screen.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/widgets/floating_tab_bar.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Tools implements FileTools {
  @override
  Future<String> scratchFolder() async => Directory.systemTemp.path;

  @override
  Future<String> documentsFolder() async => Directory.systemTemp.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async => true;

  @override
  Future<String?> pickBackup() async => null;
}

void main() {
  late AppDatabase db;
  late int planId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    planId = await db.createPlan('Push', [
      all.firstWhere((e) => e.name == 'Barbell bench press').id,
      all.firstWhere((e) => e.name == 'Overhead cable triceps extension').id,
    ]);
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1, 9));
    await db.logSet(w, all.first.id, 60, 10, DateTime(2026, 12, 1, 9, 5));
  });
  tearDown(() => db.close());

  Future<void> pumpPhone(WidgetTester t, Widget home, double textScale) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 20, 12)),
          fileToolsProvider.overrideWithValue(_Tools()),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  /// Drags to the end of the page and back: nothing overflows on the way.
  Future<void> scrollThrough(WidgetTester t) async {
    final page = find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first;
    final position = t.state<ScrollableState>(page).position;
    expect(t.takeException(), isNull);
    while (position.pixels < position.maxScrollExtent) {
      await t.drag(page, const Offset(0, -300));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
    position.jumpTo(0);
    await t.pumpAndSettle();
  }

  group('Today at text x3.1', () {
    Future<void> pumpToday(WidgetTester t, String title) async {
      await pumpPhone(t, Scaffold(body: TodayView(onStart: () {})), 3.1);
      expect(t.widget<Text>(find.byKey(const Key('today-title'))).data, title);
      await scrollThrough(t);
    }

    Future<void> log(DateTime at, {bool finish = true}) async {
      final bench = (await db.allDayPlans()).single;
      final w = await db.startWorkout(bench.id, at);
      final all = await db.catalogue();
      await db.logSet(
        w,
        all.firstWhere((e) => e.name == 'Barbell bench press').id,
        102.5,
        12,
        at,
      );
      if (finish) {
        await db.finishWorkout(w, at.add(const Duration(minutes: 65)));
      }
    }

    testWidgets('next workout, with targets', (t) async {
      await log(DateTime(2026, 12, 16, 10));
      await pumpToday(t, 'Push');
      expect(find.byKey(const Key('start-workout')), findsOneWidget);
    });

    testWidgets('rest day', (t) async {
      await db.setActiveSplit(
        await db.saveSplit(name: 'Push', days: [planId, null, null]),
      );
      await log(DateTime(2026, 12, 19, 10));
      await pumpToday(t, 'Rest day');
    });

    testWidgets('workout done', (t) async {
      await log(DateTime(2026, 12, 20, 10));
      await pumpToday(t, 'Push');
      expect(find.byKey(const Key('see-workout')), findsOneWidget);
    });

    testWidgets('workout not finished', (t) async {
      await log(DateTime(2026, 12, 20, 10), finish: false);
      await pumpToday(t, 'Push');
      expect(find.byKey(const Key('continue-workout')), findsOneWidget);
    });

    testWidgets('first day', (t) async {
      await db.delete(db.setEntries).go();
      await db.delete(db.workouts).go();
      await pumpPhone(t, Scaffold(body: TodayView(onStart: () {})), 3.1);
      expect(find.byKey(const Key('today-first')), findsOneWidget);
      await scrollThrough(t);
    });

    testWidgets('no plan', (t) async {
      await db.deletePlan(planId);
      await pumpPhone(t, Scaffold(body: TodayView(onStart: () {})), 3.1);
      expect(find.byKey(const Key('today-no-plan')), findsOneWidget);
      await scrollThrough(t);
    });
  });

  group('text x3.1', () {
    // A followed split, a plan outside it, and sessions this week and before.
    setUp(() async {
      final all = await db.catalogue();
      final legs = await db.createPlan('Legs', [all[1].id]);
      await db.setActiveSplit(
        await db.saveSplit(
          name: 'Push, Pull, Legs',
          days: [planId, null, planId, null, planId, null, null],
        ),
      );
      await db.saveSplit(name: 'Legs twice a week', days: [legs, null]);
      for (final day in [8, 15, 16]) {
        final w = await db.startWorkout(planId, DateTime(2026, 12, day, 10));
        await db.logSet(
          w,
          all.first.id,
          102.5,
          12,
          DateTime(2026, 12, day, 10, 5),
        );
        await db.finishWorkout(w, DateTime(2026, 12, day, 11));
      }
    });

    /// Opens a tab from Today.
    Future<void> openTab(WidgetTester t, IconData icon) async {
      await pumpPhone(t, const Shell(), 3.1);
      expect(t.takeException(), isNull);
      await t.tap(find.byIcon(icon).first);
      await settle(t);
    }

    testWidgets('Workout tab, all three pages', (t) async {
      await openTab(t, Icons.fitness_center);
      await scrollThrough(t);
      for (final page in ['plans', 'splits']) {
        await t.tap(find.byKey(Key('workout-tab-$page')));
        await settle(t);
        await scrollThrough(t);
      }
    });

    testWidgets('History tab, and picking what to compare', (t) async {
      await openTab(t, Icons.history);
      await scrollThrough(t);
      await t.tap(find.byKey(const Key('compare-start')));
      await settle(t);
      await scrollThrough(t);
    });
  });

  for (final scale in [1.0, 1.4]) {
    group('text x$scale', () {
      testWidgets('Settings', (t) async {
        await pumpPhone(t, const SettingsScreen(), scale);
        expect(find.text('Back up now'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Today with the backup note and the gear', (t) async {
        await pumpPhone(t, Scaffold(body: TodayView(onStart: () {})), scale);
        expect(find.byKey(const Key('backup-note')), findsOneWidget);
        expect(find.byKey(const Key('settings-button')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Workout screen with last time', (t) async {
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        expect(find.byKey(const Key('target-line')), findsOneWidget);
        expect(find.text('Last 60×10'), findsOneWidget);
        expect(find.byKey(const Key('exercise-menu')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Workout screen with the rest timer off', (t) async {
        await db.putSetting('restTimer', 'off');
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        expect(t.takeException(), isNull);
      });

      testWidgets('Swap sheet', (t) async {
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        await t.tap(find.byKey(const Key('exercise-menu')));
        await t.pumpAndSettle();
        await t.tap(find.text('Swap exercise'));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pumpAndSettle();
        expect(find.byKey(const Key('swap-search')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Your own exercise form', (t) async {
        await pumpPhone(t, const CustomExerciseScreen(), scale);
        expect(find.byKey(const Key('custom-name')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Progress list and exercise screen, long names and values', (
        t,
      ) async {
        final all = await db.catalogue();
        final long = all.firstWhere(
          (e) => e.name == 'Overhead cable triceps extension',
        );
        final w = await db.startWorkout(planId, DateTime(2026, 12, 10, 9));
        await db.logSet(w, long.id, 102.5, 12, DateTime(2026, 12, 10, 9, 5));
        await pumpPhone(t, const Scaffold(body: ProgressView()), scale);
        expect(find.byKey(Key('progress-row-${long.id}')), findsOneWidget);
        expect(t.takeException(), isNull);

        await t.tap(find.byKey(Key('progress-row-${long.id}')));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await t.pumpAndSettle();
        // Down to the last row: nothing overflows on the way.
        for (final f in [
          find.text('Total volume, kg'),
          find.text('1Y'),
          find.text('Past sessions'),
        ]) {
          await t.scrollUntilVisible(
            f,
            150,
            scrollable: find.byType(Scrollable).first,
          );
          expect(t.takeException(), isNull);
        }
      });

      testWidgets('Progress range button sits on the title row', (t) async {
        final ex = (await db.catalogue())[1];
        final other = await db.createPlan('Arms', [ex.id]);
        final w = await db.startWorkout(other, DateTime(2026, 12, 11, 9));
        await db.logSet(w, ex.id, 20, 10, DateTime(2026, 12, 11, 9));
        await pumpPhone(t, const Scaffold(body: ProgressView()), scale);
        final range = find.byKey(const Key('range-menu'));
        final title = find.text('Progress');
        expect(t.getCenter(range).dy, closeTo(t.getCenter(title).dy, 8));
        expect(t.getTopLeft(range).dx, greaterThan(t.getTopRight(title).dx));
        expect(t.getSize(range).height, greaterThanOrEqualTo(44));
        expect(t.takeException(), isNull);
      });

      testWidgets('bottom bar collapses when scrolled, expands at the top', (
        t,
      ) async {
        final all = await db.catalogue();
        final w = await db.startWorkout(planId, DateTime(2026, 12, 12, 9));
        for (final e in all.take(14)) {
          await db.logSet(w, e.id, 40, 10, DateTime(2026, 12, 12, 9, 5));
        }
        await pumpPhone(t, const Shell(), scale);
        await t.tap(find.text('Progress'));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await t.pumpAndSettle();
        double fade(String key) =>
            t.widget<AnimatedOpacity>(find.byKey(Key(key))).opacity;
        // At the top: the full bar.
        expect(fade('tab-bar-fade'), 1);
        expect(fade('tab-circle-fade'), 0);

        // Scrolled: only the round button, with the Progress icon.
        await t.drag(find.byType(ListView).first, const Offset(0, -400));
        await t.pumpAndSettle();
        expect(fade('tab-bar-fade'), 0);
        expect(fade('tab-circle-fade'), 1);
        expect(find.byType(CollapsedTabButton), findsOneWidget);

        // Tapping the button brings the full bar back.
        await t.tap(find.byType(CollapsedTabButton));
        await t.pumpAndSettle();
        expect(fade('tab-bar-fade'), 1);

        // Back at the top: still the full bar.
        await t.drag(find.byType(ListView).first, const Offset(0, -400));
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView).first, const Offset(0, 800));
        await t.pumpAndSettle();
        expect(fade('tab-bar-fade'), 1);
        expect(t.takeException(), isNull);
      });

      testWidgets('Plan builder with a long plan and drag handles', (t) async {
        await pumpPhone(
          t,
          PlanBuilderScreen(editing: (await db.allDayPlans()).single),
          scale,
        );
        expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
        expect(t.takeException(), isNull);
      });
    });
  }
}
