import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    setCustomMuscles({});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> openBuilder(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 9000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => db.seedCatalogueIfEmpty());
    await t.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWith((ref) => db)],
        child: MaterialApp(
          theme: buildTheme(),
          home: const PlanBuilderScreen(),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> openOwnForm(WidgetTester t) async {
    await openBuilder(t);
    await t.ensureVisible(find.byKey(const Key('add-own-exercise')));
    await t.tap(find.byKey(const Key('add-own-exercise')));
    await settle(t);
  }

  bool saveEnabled(WidgetTester t) =>
      t.widget<FilledButton>(find.byKey(const Key('custom-save'))).onPressed !=
      null;

  testWidgets('Save needs a name and a main muscle', (t) async {
    await openOwnForm(t);
    expect(saveEnabled(t), isFalse);

    await t.enterText(find.byKey(const Key('custom-name')), 'Landmine press');
    await t.pump();
    expect(saveEnabled(t), isFalse);

    await t.tap(find.byKey(const Key('custom-muscle-upperChest')));
    await t.pump();
    expect(saveEnabled(t), isTrue);
  });

  testWidgets('tapping a muscle cycles main, helping, none', (t) async {
    await openOwnForm(t);
    final chip = find.byKey(const Key('custom-muscle-lats'));
    ChoiceChip read() => t.widget<ChoiceChip>(chip);

    expect(read().selected, isFalse);
    await t.tap(chip);
    await t.pump();
    expect(read().selected, isTrue);
    expect(read().selectedColor, Tokens.coral); // main

    await t.tap(chip);
    await t.pump();
    expect(read().selected, isTrue);
    expect(read().selectedColor, Tokens.green); // helping

    await t.tap(chip);
    await t.pump();
    expect(read().selected, isFalse);
  });

  testWidgets('saves the exercise and adds it to the plan', (t) async {
    await openOwnForm(t);
    await t.enterText(find.byKey(const Key('custom-name')), 'Landmine press');
    await t.tap(find.byKey(const Key('custom-category-push')));
    await t.tap(find.byKey(const Key('custom-equipment-Barbell')));
    await t.tap(find.byKey(const Key('custom-muscle-upperChest')));
    await t.tap(find.byKey(const Key('custom-muscle-frontDelt')));
    await t.tap(find.byKey(const Key('custom-muscle-frontDelt'))); // helping
    await t.pump();

    await t.tap(find.byKey(const Key('custom-save')));
    await settle(t);

    // Back on the builder with the new exercise already picked.
    expect(find.text('Your plan (1)'.toUpperCase()), findsOneWidget);
    expect(find.text('Landmine press'), findsWidgets);
    expect(find.text('Upper chest'), findsWidgets);

    final saved = (await t.runAsync(() => db.catalogue()))!.last;
    expect(saved.name, 'Landmine press');
    expect(saved.isCustom, isTrue);
    expect(muscleInfo('Landmine press').primary, [Muscle.upperChest]);
    expect(muscleInfo('Landmine press').secondary, [Muscle.frontDelt]);
  });

  testWidgets('a name that is taken shows a message', (t) async {
    await openOwnForm(t);
    await t.enterText(
      find.byKey(const Key('custom-name')),
      'barbell bench press',
    );
    await t.tap(find.byKey(const Key('custom-muscle-upperChest')));
    await t.pump();
    await t.tap(find.byKey(const Key('custom-save')));
    await settle(t);

    expect(
      find.text('An exercise with that name already exists.'),
      findsOneWidget,
    );
    expect((await t.runAsync(() => db.catalogue()))!.length, lessThan(100));
    expect(
      (await t.runAsync(() => db.catalogue()))!.any((e) => e.isCustom),
      isFalse,
    );
  });

  testWidgets('an own exercise is listed under its day and can be deleted', (
    t,
  ) async {
    await t.runAsync(() async {
      await db.seedCatalogueIfEmpty();
      await db.addCustomExercise(
        name: 'Mine',
        category: ExerciseCategory.pull,
        equipment: 'Cable',
        muscles: (primary: [Muscle.lats], secondary: []),
      );
    });
    await openBuilder(t);
    expect(find.text('Mine'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(InkWell, 'Mine'),
        matching: find.text('Lats · Cable'),
      ),
      findsOneWidget,
    );

    await t.tap(find.byTooltip('Delete Mine'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('delete-own-confirm')));
    await settle(t);

    expect(find.text('Mine'), findsNothing);
    expect(
      (await t.runAsync(() => db.catalogue()))!.any((e) => e.name == 'Mine'),
      isFalse,
    );
  });

  testWidgets('catalogue exercises have no delete button', (t) async {
    await openBuilder(t);
    expect(find.byTooltip('Delete Barbell bench press'), findsNothing);
  });

  testWidgets('an own exercise that is in a plan stays when deleting', (
    t,
  ) async {
    late int id;
    await t.runAsync(() async {
      await db.seedCatalogueIfEmpty();
      id = await db.addCustomExercise(
        name: 'Mine',
        category: ExerciseCategory.pull,
        equipment: 'Cable',
        muscles: (primary: [Muscle.lats], secondary: []),
      );
      await db.createPlan('Pull', [id]);
    });
    await openBuilder(t);
    await t.tap(find.byTooltip('Delete Mine'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('delete-own-confirm')));
    await settle(t);

    expect(
      find.text('It is in a plan or a session, so it stays.'),
      findsOneWidget,
    );
    expect(find.text('Mine'), findsOneWidget);
  });
}
