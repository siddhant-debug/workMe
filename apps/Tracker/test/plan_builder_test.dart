import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/plans_view.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pumpApp(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => db.seedCatalogueIfEmpty());
    await t.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWith((ref) => db)],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await t.pumpAndSettle();
  }

  // A launcher so the builder can pop back to something.
  Widget launcher() => Builder(
    builder: (context) => Scaffold(
      body: TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<bool>(builder: (_) => const PlanBuilderScreen()),
        ),
        child: const Text('open'),
      ),
    ),
  );

  Future<void> openBuilder(WidgetTester t) async {
    await pumpApp(t, launcher());
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  FilledButton saveButton(WidgetTester t) =>
      t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save plan'));

  group('PlanBuilderScreen', () {
    testWidgets('Save is off until there is a name and an exercise', (t) async {
      await openBuilder(t);
      expect(saveButton(t).onPressed, isNull);

      await t.enterText(find.byKey(const Key('planName')), 'Push A');
      await t.pump();
      expect(saveButton(t).onPressed, isNull);

      await t.tap(find.text('Barbell bench press'));
      await t.pump();
      expect(saveButton(t).onPressed, isNotNull);
    });

    testWidgets('search narrows the catalogue and keeps what is picked', (
      t,
    ) async {
      await openBuilder(t);
      await t.tap(find.text('Barbell bench press'));
      await t.pump();

      expect(find.byKey(const Key('plan-search')), findsNothing);
      await t.tap(find.byKey(const Key('plan-search-button')));
      await t.pump();
      await t.enterText(find.byKey(const Key('plan-search')), 'PULL-UP');
      await t.pump();
      expect(find.text('Pull-ups'), findsOneWidget);
      // Only the row in "Your plan" is left of the bench press.
      expect(find.text('Barbell bench press'), findsOneWidget);
      expect(find.byTooltip('Remove Barbell bench press'), findsOneWidget);
      expect(find.byTooltip('Muscles for Barbell bench press'), findsNothing);

      await t.enterText(find.byKey(const Key('plan-search')), 'zzz');
      await t.pump();
      expect(find.text('No exercise matches.'), findsOneWidget);

      // Closing the search brings the whole list back.
      await t.tap(find.byKey(const Key('plan-search-button')));
      await t.pump();
      expect(find.byKey(const Key('plan-search')), findsNothing);
      expect(find.text('No exercise matches.'), findsNothing);
      expect(find.text('Pull-ups'), findsOneWidget);
    });

    testWidgets('body part tabs filter the catalogue', (t) async {
      await openBuilder(t);
      expect(find.text('Barbell bench press'), findsOneWidget);
      expect(find.text('Pull-ups'), findsOneWidget);
      // All is grouped under the body parts.
      for (final part in ['Chest', 'Back', 'Shoulders', 'Arms', 'Legs']) {
        expect(find.byKey(Key('group-$part')), findsOneWidget);
      }
      expect(find.text('Push'), findsNothing);
      expect(find.text('Pull'), findsNothing);

      await t.tap(find.text('Back').first);
      await t.pumpAndSettle();
      expect(find.text('Pull-ups'), findsOneWidget);
      expect(find.text('Barbell bench press'), findsNothing);
      expect(find.byKey(const Key('group-Back')), findsNothing);
    });

    testWidgets('tapping a picked exercise again removes it', (t) async {
      await openBuilder(t);
      await t.enterText(find.byKey(const Key('planName')), 'Push A');
      await t.tap(find.text('Barbell bench press'));
      await t.pump();
      expect(saveButton(t).onPressed, isNotNull);

      // Now listed in "Your plan" and in the catalogue: tap the catalogue one.
      await t.tap(find.text('Barbell bench press').last);
      await t.pump();
      expect(saveButton(t).onPressed, isNull);
    });

    testWidgets('saves the plan with the exercises in the order shown', (
      t,
    ) async {
      await openBuilder(t);
      await t.enterText(find.byKey(const Key('planName')), '  Push A ');
      await t.tap(find.text('Barbell bench press'));
      await t.pump();
      await t.tap(find.text('Incline barbell bench press').last);
      await t.pump();

      // Drag the second row's handle above the first row.
      final g = await t.startGesture(
        t.getCenter(find.byType(ReorderableDragStartListener).last),
      );
      await t.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 8; i++) {
        await g.moveBy(const Offset(0, -12));
        await t.pump(const Duration(milliseconds: 50));
      }
      await g.up();
      await t.pumpAndSettle();

      await t.tap(find.widgetWithText(FilledButton, 'Save plan'));
      await t.pumpAndSettle();

      final plans = await t.runAsync(() => db.allDayPlans());
      expect(plans!.map((p) => p.name), ['Push A']);
      final ex = await t.runAsync(() => db.exercisesOfPlan(plans.single.id));
      expect(ex!.map((e) => e.name), [
        'Incline barbell bench press',
        'Barbell bench press',
      ]);
      // Back on the launcher.
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets(
      'a name that is already used shows a message and saves nothing',
      (t) async {
        await t.runAsync(() async {
          await db.seedCatalogueIfEmpty();
          final ex = (await db.catalogue()).first;
          await db.createPlan('Push A', [ex.id]);
        });
        await openBuilder(t);
        await t.enterText(find.byKey(const Key('planName')), 'push a');
        await t.tap(find.text('Barbell bench press'));
        await t.pump();
        await t.tap(find.widgetWithText(FilledButton, 'Save plan'));
        await t.pumpAndSettle();

        expect(
          find.text('A plan with that name already exists.'),
          findsOneWidget,
        );
        final plans = await t.runAsync(() => db.allDayPlans());
        expect(plans!.length, 1);
      },
    );
  });

  group('PlansView', () {
    testWidgets('empty state offers a New plan button', (t) async {
      await pumpApp(t, const Scaffold(body: PlansView()));
      expect(
        find.text('Build one from the exercise catalogue.'),
        findsOneWidget,
      );
      expect(find.text('New plan'), findsOneWidget);
      await t.tap(find.byKey(const Key('new-plan')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('planName')), findsOneWidget);
    });

    testWidgets('lists each plan with its exercise count', (t) async {
      await t.runAsync(() async {
        await db.seedCatalogueIfEmpty();
        final all = await db.catalogue();
        await db.createPlan('Push A', [all[0].id, all[1].id, all[2].id]);
        await db.createPlan('Pull A', [all[40].id]);
      });
      await pumpApp(t, const Scaffold(body: PlansView()));
      await t.tap(find.byKey(const Key('workout-tab-plans')));
      await t.pumpAndSettle();
      expect(find.text('Push A'), findsOneWidget);
      expect(find.text('3 exercises · never trained'), findsOneWidget);
      expect(find.text('Pull A'), findsOneWidget);
      expect(find.text('1 exercise · never trained'), findsOneWidget);
    });
  });
}
