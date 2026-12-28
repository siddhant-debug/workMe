import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';

void main() {
  late AppDatabase db;
  late List<Exercise> ex;
  late int pushId;
  late int pullId;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).take(6).toList();
    pushId = await db.createPlan('Push', [ex[0].id, ex[1].id]);
    pullId = await db.createPlan('Pull', [ex[2].id]);
  });
  tearDown(() => db.close());

  Future<void> wait(WidgetTester t) =>
      t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));

  Future<void> settle(WidgetTester t) async {
    await wait(t);
    await t.pumpAndSettle();
  }

  Future<void> pumpPlans(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: PlansView()),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> openMenu(WidgetTester t, String plan, String item) async {
    await t.tap(find.byTooltip('Options for $plan'));
    await t.pumpAndSettle();
    await t.tap(find.text(item));
    await settle(t);
  }

  testWidgets('a plan card lists its exercises and when it was trained', (
    t,
  ) async {
    await pumpPlans(t);
    expect(find.text('2 exercises'), findsOneWidget);
    expect(find.text('1 exercise'), findsOneWidget);
    expect(find.text('${ex[0].name}, ${ex[1].name}'), findsOneWidget);
    expect(find.text(ex[2].name), findsOneWidget);
    expect(find.text('Never trained'), findsNWidgets(2));
  });

  testWidgets('shows how long ago each plan was trained', (t) async {
    await t.runAsync(() async {
      await db.startWorkout(pushId, DateTime(2026, 12, 13, 9));
      await db.startWorkout(pullId, DateTime(2026, 12, 16, 7));
    });
    await pumpPlans(t);
    expect(find.text('Trained 3 days ago'), findsOneWidget);
    expect(find.text('Trained today'), findsOneWidget);
  });

  testWidgets('a long plan shows two exercises until it is opened', (t) async {
    await t.runAsync(() => db.createPlan('Big', [for (final e in ex) e.id]));
    await pumpPlans(t);
    // Push has the same first two.
    expect(find.text('${ex[0].name}, ${ex[1].name}'), findsNWidgets(2));
    expect(find.text(ex[5].name), findsNothing);
    // Plans are listed by the order they were made, so Big is the last one.
    await t.tap(find.text('Show exercises').last);
    await t.pump();
    for (final e in ex) {
      expect(find.byTooltip('Muscles for ${e.name}'), findsOneWidget);
    }
    await t.tap(find.text('Hide exercises'));
    await t.pump();
    expect(find.text(ex[5].name), findsNothing);
  });

  testWidgets('Start opens that plan\'s workout', (t) async {
    await pumpPlans(t);
    await t.tap(find.byTooltip('Start Pull'));
    await settle(t);
    expect(find.text('Exercise 1 of 1'), findsOneWidget);
  });

  group('edit', () {
    testWidgets('opens the builder filled in with the plan', (t) async {
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Edit');
      expect(find.text('Edit plan'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byKey(const Key('planName'))).controller!.text,
        'Push',
      );
      expect(find.text('YOUR PLAN (2)'), findsOneWidget);
    });

    testWidgets('renaming and removing an exercise saves both', (t) async {
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Edit');
      await t.enterText(find.byKey(const Key('planName')), 'Chest day');
      await t.tap(find.byTooltip('Remove ${ex[1].name}'));
      await t.pump();
      await t.tap(find.text('Save plan'));
      await settle(t);

      expect(find.text('Chest day'), findsOneWidget);
      expect(find.text('Push'), findsNothing);
      final plans = (await t.runAsync(() => db.allDayPlans()))!;
      final edited = plans.firstWhere((p) => p.id == pushId);
      expect(edited.name, 'Chest day');
      final saved = (await t.runAsync(() => db.exercisesOfPlan(pushId)))!;
      expect(saved.map((e) => e.id), [ex[0].id]);
    });

    testWidgets('saving without a rename is allowed', (t) async {
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Edit');
      await t.tap(find.text('Save plan'));
      await settle(t);
      expect(find.text('Edit plan'), findsNothing);
      expect(find.text('Push'), findsOneWidget);
    });

    testWidgets('another plan\'s name is refused', (t) async {
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Edit');
      await t.enterText(find.byKey(const Key('planName')), 'pull');
      await t.tap(find.text('Save plan'));
      await settle(t);
      expect(
        find.text('A plan with that name already exists.'),
        findsOneWidget,
      );
      final plans = (await t.runAsync(() => db.allDayPlans()))!;
      expect(plans.firstWhere((p) => p.id == pushId).name, 'Push');
    });
  });

  group('delete', () {
    testWidgets('asks first, then removes the plan and keeps the sessions', (
      t,
    ) async {
      await t.runAsync(() async {
        final w = await db.startWorkout(pushId, DateTime(2026, 12, 14, 9));
        await db.logSet(w, ex[0].id, 40, 10, DateTime(2026, 12, 14, 9));
      });
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Delete');
      expect(find.text('Delete Push?'), findsOneWidget);
      await t.tap(find.text('Delete plan'));
      await settle(t);

      expect(find.text('Push'), findsNothing);
      expect(find.text('Pull'), findsOneWidget);
      final workouts = (await t.runAsync(() => db.select(db.workouts).get()))!;
      expect(workouts.single.planId, isNull);
      expect(
        await t.runAsync(() => db.select(db.setEntries).get()),
        hasLength(1),
      );
    });

    testWidgets('Cancel keeps the plan', (t) async {
      await pumpPlans(t);
      await openMenu(t, 'Push', 'Delete');
      await t.tap(find.text('Cancel'));
      await settle(t);
      expect(find.text('Push'), findsOneWidget);
    });
  });
}
