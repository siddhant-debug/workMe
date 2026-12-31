import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/custom_exercise_screen.dart';
import 'package:tracker/ui/edit_session_screen.dart';
import 'package:tracker/ui/muscle_views.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/widgets/round_back_button.dart';
import 'package:tracker/ui/widgets/segments.dart';
import 'package:tracker/ui/workout_screen.dart';

/// Issues found in the UI review of 23 Dec 2026.
void main() {
  late AppDatabase db;
  late List<Exercise> all;
  late Exercise bench;
  late Exercise pullUps;
  late int plan;

  final now = DateTime(2026, 12, 20, 12);
  const phone = Size(390, 844);
  const small = Size(375, 667);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    // Past the first-launch setup.
    await db.putSetting('setupDone', 'on');
    all = await db.catalogue();
    bench = all.firstWhere((e) => e.name == 'Barbell bench press');
    pullUps = all.firstWhere((e) => e.name == 'Pull-ups');
    plan = await db.createPlan('Push', [
      bench.id,
      all.firstWhere((e) => e.name == 'Overhead cable triceps extension').id,
    ]);
  });
  tearDown(() => db.close());

  Future<int> log(DateTime at, Exercise e, List<(double, int)> sets) async {
    final w = await db.startWorkout(plan, at);
    for (final (kg, reps) in sets) {
      await db.logSet(w, e.id, kg, reps, at);
    }
    await db.finishWorkout(w, at.add(const Duration(minutes: 40)));
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    Size size = phone,
    double text = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  Future<void> openDetail(WidgetTester t, Exercise e) async {
    await pump(t, const Scaffold(body: ProgressView()));
    await t.tap(find.byKey(Key('progress-row-${e.id}')));
    await settle(t);
  }

  group('workout screen', () {
    const varied = [(60.0, 10), (62.5, 9), (65.0, 8), (67.5, 6), (70.0, 5)];

    for (final (name, size) in [('SE', small), ('iPhone 13', phone)]) {
      for (final text in [1.0, 1.4]) {
        testWidgets('$name, text x$text: the steppers stay above Log set '
            'without scrolling', (t) async {
          await log(DateTime(2026, 12, 10, 9), bench, varied);
          await pump(t, WorkoutScreen(planId: plan), size: size, text: text);
          expect(t.takeException(), isNull);

          final button = t.getRect(find.byType(FilledButton));
          final list = t.getRect(find.byType(ListView));
          for (final tip in [
            'Weight up',
            'Weight down',
            'Reps up',
            'Reps down',
          ]) {
            final r = t.getRect(find.byTooltip(tip));
            expect(r.top, greaterThanOrEqualTo(list.bottom), reason: tip);
            expect(r.bottom, lessThanOrEqualTo(button.top), reason: tip);
          }
          expect(button.bottom, lessThanOrEqualTo(size.height));
          expect(list.height, greaterThan(200));

          // Editing a set adds a row of buttons at the bottom.
          await t.tap(find.textContaining(RegExp('^Log ')));
          await settle(t);
          await t.scrollUntilVisible(
            find.byKey(const Key('set-1-row')),
            60,
            scrollable: find.descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.byKey(const Key('set-1-row')));
          await settle(t);
          expect(find.textContaining(RegExp('^Update to ')), findsOneWidget);
          expect(
            t.getRect(find.text('Cancel')).bottom,
            lessThanOrEqualTo(size.height),
          );
          expect(t.takeException(), isNull);
        });
      }
    }

    testWidgets('last time has its own line below the target', (t) async {
      await log(DateTime(2026, 12, 10, 9), bench, varied);
      await pump(t, WorkoutScreen(planId: plan));
      expect(
        t.getRect(find.text('Last 60×10')).top,
        greaterThanOrEqualTo(
          t.getRect(find.byKey(const Key('target-line'))).bottom,
        ),
      );
    });

    testWidgets('a logged set gives a light tap', (t) async {
      final felt = <Object?>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') felt.add(call.arguments);
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(t, WorkoutScreen(planId: plan));
      await t.tap(find.byTooltip('Reps up'));
      await settle(t);
      expect(felt, ['HapticFeedbackType.lightImpact']);
      felt.clear();
      await t.tap(find.textContaining(RegExp('^Log ')));
      await settle(t);
      expect(felt, ['HapticFeedbackType.lightImpact']);
    });
  });

  test('the iPhone app is portrait only', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final phoneList = plist
        .split('<key>UISupportedInterfaceOrientations</key>')[1]
        .split('</array>')[0];
    expect(phoneList, contains('UIInterfaceOrientationPortrait<'));
    expect(phoneList, isNot(contains('Landscape')));
  });

  testWidgets('the clock and battery icons are light', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          // No loading screen.
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: const TrackerApp(),
      ),
    );
    await settle(t);
    expect(SystemChrome.latestStyle?.statusBarBrightness, Brightness.dark);
  });

  test("the theme uses the app's own colours, not Flutter's defaults", () {
    final c = buildTheme().colorScheme;
    final own = {
      Tokens.bg,
      Tokens.text,
      Tokens.accent,
      Tokens.hero,
      Tokens.coral,
    };
    for (final colour in [
      c.primary,
      c.onPrimary,
      c.primaryContainer,
      c.secondary,
      c.onSecondary,
      c.secondaryContainer,
      c.onSecondaryContainer,
      c.tertiary,
      c.tertiaryContainer,
      c.error,
      c.onError,
      c.surface,
      c.onSurface,
    ]) {
      expect(own, contains(colour));
    }
  });

  group('exercise chart', () {
    test('weight labels are even steps with room around the values', () {
      expect(weightAxis(30, 40), (min: 25.0, max: 45.0, step: 5.0));
      expect(weightAxis(60, 60), (min: 57.5, max: 62.5, step: 2.5));
      expect(weightAxis(0, 0), (min: 0.0, max: 2.5, step: 2.5));
      for (final (low, high) in [(2.5, 7.5), (20.0, 100.0), (61.3, 140.0)]) {
        final a = weightAxis(low, high);
        expect(a.min, lessThanOrEqualTo(low));
        expect(a.max, greaterThan(high));
        expect((a.max - a.min) / a.step, lessThanOrEqualTo(5));
        expect(a.min % a.step, 0);
      }
    });

    testWidgets('starts at the first session and shows dates', (t) async {
      await log(DateTime(2026, 12, 8, 12), bench, [(60, 8)]);
      await log(DateTime(2026, 12, 14, 12), bench, [(62.5, 8)]);
      await openDetail(t, bench);
      // Dates only under the two sessions: none between them, after them or
      // under the next target.
      final chart = find.byKey(const Key('progress-chart'));
      for (final d in ['8 Dec', '14 Dec']) {
        expect(
          find.descendant(of: chart, matching: find.text(d)),
          findsOneWidget,
          reason: d,
        );
      }
      expect(
        find.descendant(of: chart, matching: find.textContaining('Dec')),
        findsNWidgets(2),
      );
      expect(find.byKey(const Key('one-session-hint')), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('one session, today: a hint and one date', (t) async {
      await log(now, bench, [(60, 8)]);
      await openDetail(t, bench);
      expect(find.byKey(const Key('one-session-hint')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('progress-chart')),
          matching: find.textContaining('Dec'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('no 1RM for bodyweight exercises with added weight', (t) async {
    await log(DateTime(2026, 12, 14, 9), pullUps, [(10, 8)]);
    await openDetail(t, pullUps);
    expect(find.text('+10 kg × 8'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('filter and range buttons are at least 44 high', (t) async {
    await pump(
      t,
      Scaffold(
        body: ListView(
          children: [
            Segments<String>(
              values: const ['All', 'Push', 'Pull', 'Legs'],
              selected: 'All',
              label: (s) => s,
              onSelect: (_) {},
            ),
          ],
        ),
      ),
    );
    double height(Finder text) => t
        .getSize(
          find.ancestor(of: text, matching: find.byType(GestureDetector)).first,
        )
        .height;
    expect(height(find.text('Push')), greaterThanOrEqualTo(44));

    await log(DateTime(2026, 12, 14, 9), bench, [(60, 8)]);
    await openDetail(t, bench);
    expect(height(find.text('3M')), greaterThanOrEqualTo(44));
    // The weekly card is further down the sheet.
    await t.scrollUntilVisible(
      find.byKey(const Key('metric-volume')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    for (final m in ['volume', 'sets', 'sessions']) {
      final size = t.getSize(find.byKey(Key('metric-$m')));
      expect(size.height, greaterThanOrEqualTo(44));
      expect(size.width, lessThan(200)); // still a pill, not a full row
    }
  });

  testWidgets('every screen has the same back button', (t) async {
    final w = await log(DateTime(2026, 12, 14, 9), bench, [(60, 8)]);
    final session = (await t.runAsync(
      () => db.history(),
    ))!.firstWhere((s) => s.workout.id == w);
    for (final screen in [
      WorkoutScreen(planId: plan),
      EditSessionScreen(session: session),
      const MuscleGuideScreen(),
      const SettingsScreen(),
      const PlanBuilderScreen(),
      const CustomExerciseScreen(),
    ]) {
      await t.pumpWidget(const SizedBox());
      await pump(t, screen);
      expect(
        find.byType(RoundBackButton),
        findsOneWidget,
        reason: '${screen.runtimeType}',
      );
    }
    await t.pumpWidget(const SizedBox());
    await openDetail(t, bench);
    expect(find.byType(RoundBackButton), findsOneWidget);
  });

  testWidgets('Edit session writes BW and + for bodyweight', (t) async {
    await log(DateTime(2026, 12, 14, 9), pullUps, [(0, 8), (10, 6)]);
    final session = (await t.runAsync(() => db.history()))!.first;
    await pump(t, EditSessionScreen(session: session), size: small, text: 1.4);
    expect(find.text('BW'), findsOneWidget);
    expect(find.text('+10'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a long name on the Progress list is not cut', (t) async {
    final e = all.firstWhere((e) => e.name == 'Incline dumbbell press');
    await log(DateTime(2026, 12, 14, 9), e, [(20, 8)]);
    // A little wider than the phone: the test font is much wider than Apple's.
    await pump(
      t,
      const Scaffold(body: ProgressView()),
      size: const Size(440, 844),
    );
    final p = t.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text(e.name),
        matching: find.byType(RichText),
      ),
    );
    expect(p.didExceedMaxLines, isFalse);
  });
}
