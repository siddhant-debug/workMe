import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/setup_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/sheen.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';
import 'support/ready_plan_names.dart';
import 'support/widget_harness.dart';

/// Today, History and Progress when there is nothing to show yet.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Map<String, Exercise> byName;

  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    byName = {for (final e in await db.catalogue()) e.name: e};
  });
  tearDown(() {
    Tokens.use('ultraviolet');
    return db.close();
  });

  Finder key(String k) => find.byKey(Key(k));

  Future<int> plan(String name, List<String> exercises) =>
      db.createPlan(name, [for (final e in exercises) byName[e]!.id]);

  Future<int> pushDay() => plan('Push Day', pplPlans['Push Day']!);

  Future<void> session(int planId, DateTime at) async {
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, byName['Barbell bench press']!.id, 60, 10, at);
    await db.finishWorkout(w, at.add(const Duration(minutes: 40)));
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
    Widget body, {
    Size size = const Size(390, 1600),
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
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: app!,
          ),
          home: Scaffold(body: body),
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

  Widget today() => TodayView(onStart: () {});

  Finder inButton(String k, String text) =>
      find.descendant(of: key(k), matching: find.textContaining(text));

  /// No big card in the hero colour.
  void expectNoBigCard(WidgetTester t) {
    final big = find.byElementPredicate((e) {
      final colour = switch (e.widget) {
        ColoredBox(:final color) => color,
        DecoratedBox(decoration: final BoxDecoration d) => d.color,
        Material(:final color) => color,
        _ => null,
      };
      final box = e.renderObject;
      return colour == Tokens.hero &&
          box is RenderBox &&
          box.size.height > 120;
    });
    expect(big, findsNothing);
  }

  group('Today, no plan', () {
    testWidgets('asks for a plan', (t) async {
      await pump(t, today());
      expect(key('today-no-plan'), findsOneWidget);
      expect(find.text('No plan yet'), findsOneWidget);
      expect(
        find.textContaining('the list of exercises for a day'),
        findsOneWidget,
      );
      expect(inButton('empty-ready', 'Pick a ready plan'), findsOneWidget);
      expect(inButton('empty-own', 'Build my own'), findsOneWidget);
      expectTapTarget(t, key('empty-ready'));
      expectTapTarget(t, key('empty-own'));
      expect(key('start-workout'), findsNothing);
      expect(key('settings-button'), findsOneWidget);
      expect(find.textContaining('December'), findsOneWidget);
      expectNoBigCard(t);
    });

    testWidgets('greets by name', (t) async {
      await db.putSetting('name', 'Sid');
      await pump(t, today());
      expect(find.textContaining('Hi Sid'), findsOneWidget);
    });

    testWidgets('a ready plan leads to the first day', (t) async {
      await pump(t, today());
      await tap(t, 'empty-ready');
      expect(find.byType(SetupScreen), findsOneWidget);
      expect(key('plan-ppl'), findsOneWidget);
      expect(key('setup-name'), findsNothing);
      await tap(t, 'setup-start');
      expect(find.byType(SetupScreen), findsNothing);
      expect(key('today-first'), findsOneWidget);
      expect(t.widget<Text>(key('today-title')).data, 'Push Day');
    });

    testWidgets('building your own opens the plan builder', (t) async {
      await pump(t, today());
      await tap(t, 'empty-own');
      expect(find.byType(PlanBuilderScreen), findsOneWidget);
    });
  });

  group('Today, never trained', () {
    testWidgets('empty blocks and the first plan', (t) async {
      await t.runAsync(pushDay);
      await pump(t, today());
      expect(key('today-first'), findsOneWidget);
      expect(key('today-no-plan'), findsNothing);
      for (var n = 1; n <= 5; n++) {
        final box = t.widget<Sheen>(
          find
              .ancestor(
                of: key('week-block-$n'),
                matching: find.byType(Sheen),
              )
              .first,
        );
        expect(box.color, Tokens.control);
      }
      expect(key('week-block-6'), findsNothing);
      expect(find.textContaining('first block'), findsOneWidget);
      expect(find.text('5 workouts a week'), findsOneWidget);
      expect(key('week-row'), findsOneWidget);
      expect(t.widget<Text>(key('today-title')).data, 'Push Day');
      for (final name in pplPlans['Push Day']!.take(3)) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      expect(find.text('3 sets'), findsNWidgets(3));
      expect(find.textContaining('and 2 more'), findsOneWidget);
      expect(find.textContaining('No sets logged'), findsNothing);
      expectNoBigCard(t);
    });

    testWidgets('it follows the saved sets and weekly goal', (t) async {
      await db.putSetting('sets', '1');
      await db.putSetting('weeklyGoal', '2');
      await t.runAsync(() => plan('Arms', ['Barbell curl']));
      await pump(t, today());
      expect(key('week-block-2'), findsOneWidget);
      expect(key('week-block-3'), findsNothing);
      expect(find.text('2 workouts a week'), findsOneWidget);
      expect(find.text('1 set'), findsOneWidget);
      expect(find.textContaining('more.'), findsNothing);
    });

    testWidgets('Start workout opens that plan', (t) async {
      final id = (await t.runAsync(pushDay))!;
      await pump(t, today());
      await tap(t, 'start-workout');
      expect(t.widget<WorkoutScreen>(find.byType(WorkoutScreen)).planId, id);
    });

    testWidgets('one workout ends the first day', (t) async {
      await t.runAsync(
        () async => session(await pushDay(), DateTime(2026, 12, 1, 9)),
      );
      await pump(t, today());
      expect(key('today-first'), findsNothing);
      expect(key('today-card'), findsOneWidget);
    });
  });

  for (final (name, view, emptyKey, title) in [
    ('History', const HistoryView(), 'history-empty', 'Nothing logged yet'),
    (
      'Progress',
      const ProgressView(),
      'progress-empty',
      'Your line starts here',
    ),
  ]) {
    group('$name, never trained', () {
      testWidgets('says so and offers the first workout', (t) async {
        final id = (await t.runAsync(pushDay))!;
        await pump(t, view);
        expect(key(emptyKey), findsOneWidget);
        expect(find.text(title), findsOneWidget);
        expect(find.text(name), findsOneWidget);
        expect(inButton('empty-start', 'Start Push Day'), findsOneWidget);
        expect(key('empty-ready'), findsNothing);
        expect(key('week-total'), findsNothing);
        expect(find.textContaining('0 sessions'), findsNothing);
        expectNoBigCard(t);
        await tap(t, 'empty-start');
        expect(t.widget<WorkoutScreen>(find.byType(WorkoutScreen)).planId, id);
      });

      testWidgets('the plan is the one the split starts with', (t) async {
        await t.runAsync(() async {
          final push = await pushDay();
          final pull = await plan('Pull Day', pplPlans['Pull Day']!);
          await db.saveSplit(name: 'PP', days: [pull, push]);
        });
        await pump(t, view);
        expect(inButton('empty-start', 'Start Pull Day'), findsOneWidget);
      });

      testWidgets('the workout done from here shows on the way back', (t) async {
        final id = (await t.runAsync(pushDay))!;
        await pump(t, view);
        await tap(t, 'empty-start');
        await t.runAsync(() => session(id, now));
        Navigator.of(t.element(find.byType(WorkoutScreen))).pop();
        await settle(t);
        expect(key(emptyKey), findsNothing);
      });

      testWidgets('with no plan it offers a ready one', (t) async {
        await pump(t, view);
        expect(key(emptyKey), findsOneWidget);
        expect(key('empty-start'), findsNothing);
        expect(inButton('empty-ready', 'Pick a ready plan'), findsOneWidget);
        await tap(t, 'empty-ready');
        expect(find.byType(SetupScreen), findsOneWidget);
        expect(key('plan-ppl'), findsOneWidget);
        await tap(t, 'setup-start');
        expect(find.byType(SetupScreen), findsNothing);
        expect(inButton('empty-start', 'Start Push Day'), findsOneWidget);
      });
    });
  }

  group('History, nothing this week', () {
    testWidgets('one short line, no zero card', (t) async {
      await t.runAsync(
        () async => session(await pushDay(), DateTime(2026, 12, 8, 9)),
      );
      await pump(t, const HistoryView());
      expect(key('week-none'), findsOneWidget);
      expect(t.getSize(key('week-none')).height, lessThan(80));
      expect(key('week-total'), findsNothing);
      expect(find.textContaining('0 sessions'), findsNothing);
      expect(find.textContaining('0% of'), findsNothing);
      expect(find.text('Last week'), findsOneWidget);
      expect(key('history-empty'), findsNothing);
    });

    // A plan only gets a tab once it has a session, so this is a tab whose
    // sessions are all older than this week.
    testWidgets('a plan tab with nothing this week has no zero card', (t) async {
      await t.runAsync(() async {
        await session(await pushDay(), DateTime(2026, 12, 15, 9));
        await session(
          await plan('Pull Day', pplPlans['Pull Day']!),
          DateTime(2026, 12, 8, 9),
        );
      });
      await pump(t, const HistoryView());
      expect(t.widget<Text>(key('week-total')).data, '600 kg');
      await tap(t, 'plan-tab-2');
      expect(key('plan-tab-2-current'), findsOneWidget);
      expect(key('week-none'), findsOneWidget);
      expect(key('week-total'), findsNothing);
      expect(find.textContaining('0 sessions'), findsNothing);
      expect(find.textContaining('0% of'), findsNothing);
      expect(find.text('Last week'), findsOneWidget);
      expect(key('history-empty'), findsNothing);
    });
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      for (final (name, hasPlan) in [('no plan', false), ('a plan', true)]) {
        testWidgets('empty screens with $name fit '
            '${size.width.toInt()}×${size.height.toInt()} at $text', (t) async {
          await db.putSetting('name', 'W' * 20);
          if (hasPlan) {
            await t.runAsync(() async {
              final id = await db.addCustomExercise(
                name: longName,
                category: ExerciseCategory.push,
                equipment: 'Dumbbell',
                muscles: (primary: [Muscle.upperChest], secondary: []),
              );
              await db.createPlan(longName, [id]);
            });
          }
          for (final (view, button) in [
            (today(), hasPlan ? 'start-workout' : 'empty-ready'),
            (const HistoryView(), hasPlan ? 'empty-start' : 'empty-ready'),
            (const ProgressView(), hasPlan ? 'empty-start' : 'empty-ready'),
          ]) {
            await pump(t, view, size: size, text: text);
            expect(t.takeException(), isNull);
            await t.ensureVisible(key(button));
            await t.pumpAndSettle();
            expectInside(t, key(button), size);
            expectTapTarget(t, key(button));
          }
        });
      }
    }
  }
}
