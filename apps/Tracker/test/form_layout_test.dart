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
import 'package:tracker/ui/custom_exercise_screen.dart';
import 'package:tracker/ui/database_error_screen.dart';
import 'package:tracker/ui/privacy_screen.dart';
import 'package:tracker/ui/edit_session_screen.dart';
import 'package:tracker/ui/muscle_views.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/split_builder_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

/// The screens without a design picture, on every phone and text scale.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() async {
    await loadAppFont();
    // A tap that misses its widget fails the test.
    WidgetController.hitTestWarningShouldBeFatal = true;
  });

  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    Widget screen,
    Size size,
    double text,
  ) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 20, 12)),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: app!,
          ),
          home: screen,
        ),
      ),
    );
    await settle(t);
  }

  /// Scrolls to [finder], then checks it is inside the screen and tappable.
  Future<void> reach(WidgetTester t, Finder finder, Size size) async {
    if (finder.evaluate().isEmpty) {
      // A row further down a lazy list is not built yet.
      await t.scrollUntilVisible(
        finder,
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    expectInside(t, finder, size);
    expectTapTarget(t, finder);
    expect(t.takeException(), isNull);
  }

  /// One test for each phone size and text scale.
  void onPhones(
    String name,
    Future<void> Function(WidgetTester t, Size size, double text) body,
  ) {
    for (final size in phones) {
      for (final text in textScalesOn(size)) {
        testWidgets(
          '$name fits ${size.width.toInt()}×${size.height.toInt()} at $text',
          (t) => body(t, size, text),
        );
      }
    }
  }

  Future<Exercise> ownExercise() async {
    final id = await db.addCustomExercise(
      name: longName,
      category: ExerciseCategory.push,
      equipment: 'Dumbbell',
      muscles: (primary: [Muscle.upperChest], secondary: []),
    );
    return (await db.catalogue()).firstWhere((e) => e.id == id);
  }

  onPhones('edit session', (t, size, text) async {
    late WorkoutDetail session;
    late Exercise e;
    await t.runAsync(() async {
      e = await ownExercise();
      final plan = await db.createPlan(longName, [e.id]);
      final at = DateTime(2026, 12, 15, 9);
      final workout = await db.startWorkout(plan, at);
      for (var i = 0; i < 7; i++) {
        await db.logSet(workout, e.id, 102.5, 12, at);
      }
      await db.finishWorkout(workout, at.add(const Duration(minutes: 50)));
      session = (await db.history()).single;
    });
    await pump(t, EditSessionScreen(session: session), size, text);
    final first = session.exercises.single.sets.first.id;
    for (final part in ['weight-down', 'weight-up', 'reps-down', 'reps-up']) {
      await reach(t, find.byKey(Key('set-$first-$part')), size);
    }
    await reach(t, find.byKey(Key('set-$first-delete')), size);
    await reach(t, find.byKey(const Key('add-exercise')), size);
    await t.tap(find.byKey(const Key('add-exercise')));
    await settle(t);
    await t.enterText(find.byKey(const Key('add-search')), 'bench');
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  onPhones('plan builder', (t, size, text) async {
    late DayPlan plan;
    await t.runAsync(() async {
      final own = await ownExercise();
      final other = (await db.catalogue()).first;
      await db.createPlan(longName, [own.id, other.id]);
      plan = (await db.allDayPlans()).single;
    });
    await pump(t, PlanBuilderScreen(editing: plan), size, text);
    expect(
      t.widget<TextField>(find.byKey(const Key('planName'))).textCapitalization,
      TextCapitalization.words,
    );
    expectTapTarget(t, find.byTooltip('Back'));
    await reach(t, find.widgetWithText(FilledButton, 'Save plan'), size);
    await reach(t, find.byTooltip('Remove $longName'), size);
    await reach(t, find.byKey(const Key('plan-search-button')), size);
    await reach(t, find.byKey(const Key('add-own-exercise')), size);
    await reach(t, find.byTooltip('Delete $longName'), size);
    await reach(t, find.byTooltip('Muscles for $longName'), size);
    // Back to the top: the catalogue is too long to drag through.
    t.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await t.pumpAndSettle();
    await reach(t, find.byKey(const Key('plan-search-button')), size);
    await t.tap(find.byKey(const Key('plan-search-button')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('plan-search')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  onPhones('split builder', (t, size, text) async {
    late List<DayPlan> plans;
    await t.runAsync(() async {
      final e = (await db.catalogue()).first;
      await db.createPlan(longName, [e.id]);
      plans = await db.allDayPlans();
    });
    await pump(t, SplitBuilderScreen(plans: plans), size, text);
    expect(
      t
          .widget<TextField>(find.byKey(const Key('splitName')))
          .textCapitalization,
      TextCapitalization.words,
    );
    expectTapTarget(t, find.byTooltip('Back'));
    await reach(t, find.widgetWithText(FilledButton, 'Save split'), size);
    final add = find.byKey(Key('add-day-${plans.single.id}'));
    await reach(t, add, size);
    // Nine days, one of them rest.
    for (var i = 0; i < 8; i++) {
      await t.ensureVisible(add);
      await t.pumpAndSettle();
      await t.tap(add);
      await t.pumpAndSettle();
    }
    await t.ensureVisible(find.byKey(const Key('add-rest')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('add-rest')));
    await t.pumpAndSettle();
    await reach(t, find.byKey(const Key('remove-day-8')), size);
    expect(find.text('Day 9 · Rest'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  onPhones('own exercise', (t, size, text) async {
    await pump(t, const CustomExerciseScreen(), size, text);
    final name = find.byKey(const Key('custom-name'));
    expect(
      t.widget<TextField>(name).textCapitalization,
      TextCapitalization.words,
    );
    await t.enterText(name, longName);
    await t.pumpAndSettle();
    expectTapTarget(t, find.byTooltip('Back'));
    await reach(t, find.byKey(const Key('custom-save')), size);
    await reach(t, find.byKey(const Key('custom-main')), size);
    await t.tap(find.byKey(const Key('custom-main')));
    await t.pumpAndSettle();
    await reach(t, find.byKey(const Key('custom-main-upperChest')), size);
    await t.tap(find.byKey(const Key('custom-main-upperChest')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  onPhones('muscle guide', (t, size, text) async {
    await pump(t, const MuscleGuideScreen(), size, text);
    expectTapTarget(t, find.byTooltip('Back'));
    final legs = find.byKey(const Key('guide-group-6'), skipOffstage: false);
    await t.ensureVisible(legs);
    await t.pumpAndSettle();
    await t.tap(legs);
    await t.pumpAndSettle();
    await reach(t, find.byKey(const Key('guide-side-back')), size);
    await t.tap(find.byKey(const Key('guide-side-back')));
    await t.pumpAndSettle();
    final chip = find.byKey(const Key('guide-chip-hamstringsInner'));
    await reach(t, chip, size);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  onPhones('database error', (t, size, text) async {
    await pump(
      t,
      DatabaseErrorScreen(error: 'SqliteException: $longName'),
      size,
      text,
    );
    await reach(t, find.byKey(const Key('db-retry')), size);
    await reach(t, find.byKey(const Key('db-share')), size);
  });

  onPhones('privacy', (t, size, text) async {
    await pump(t, const PrivacyScreen(), size, text);
    expectTapTarget(t, find.byTooltip('Back'));
    await t.scrollUntilVisible(
      find.text('Questions'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expectInside(t, find.text('Questions'), size);
    expect(t.takeException(), isNull);
  });

  onPhones('muscle sheet', (t, size, text) async {
    await pump(
      t,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMuscleSheet(context, 'Barbell bench press'),
            child: const Text('open'),
          ),
        ),
      ),
      size,
      text,
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Barbell bench press'), findsOneWidget);
    await t.ensureVisible(find.text('Helping muscles'));
    await t.pumpAndSettle();
    expectInside(t, find.text('Helping muscles'), size);
    expect(t.takeException(), isNull);
  });
}
