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

  /// Opens the [list] drop-down, ticks or unticks [muscle], closes it.
  Future<void> pick(WidgetTester t, String list, String muscle) async {
    await t.tap(find.byKey(Key('custom-$list')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('custom-$list-$muscle')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(Key('custom-$list')));
    await t.pumpAndSettle();
  }

  bool ticked(WidgetTester t, String list, String muscle) => t
      .widget<CheckboxListTile>(find.byKey(Key('custom-$list-$muscle')))
      .value!;

  testWidgets('Save needs a name and a main muscle, and says so', (t) async {
    await openOwnForm(t);
    expect(saveEnabled(t), isFalse);
    expect(find.text('Add a name and a main muscle to save.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('custom-name')), 'Landmine press');
    await t.pump();
    expect(saveEnabled(t), isFalse);
    expect(find.text('Pick a main muscle to save.'), findsOneWidget);

    await pick(t, 'main', 'upperChest');
    expect(saveEnabled(t), isTrue);
    expect(find.textContaining('to save.'), findsNothing);
  });

  testWidgets('one tap picks a muscle, and it is main or helping', (t) async {
    await openOwnForm(t);
    await pick(t, 'main', 'lats');
    await t.tap(find.byKey(const Key('custom-helping')));
    await t.pumpAndSettle();
    expect(ticked(t, 'helping', 'lats'), isFalse);

    // Ticking it as helping takes it out of main.
    await t.tap(find.byKey(const Key('custom-helping-lats')));
    await t.pumpAndSettle();
    expect(ticked(t, 'helping', 'lats'), isTrue);
    expect(saveEnabled(t), isFalse);

    await t.tap(find.byKey(const Key('custom-helping-lats')));
    await t.pumpAndSettle();
    expect(ticked(t, 'helping', 'lats'), isFalse);
  });

  testWidgets('saves the exercise and adds it to the plan', (t) async {
    await openOwnForm(t);
    await t.enterText(find.byKey(const Key('custom-name')), 'Landmine press');
    await t.tap(find.byKey(const Key('custom-category')));
    await t.pumpAndSettle();
    await t.tap(find.text('Pull').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('custom-equipment')));
    await t.pumpAndSettle();
    await t.tap(find.text('Dumbbell').last);
    await t.pumpAndSettle();
    await pick(t, 'main', 'upperChest');
    await pick(t, 'helping', 'frontDelt');

    await t.tap(find.byKey(const Key('custom-save')));
    await settle(t);

    // Back on the builder with the new exercise already picked.
    expect(find.text('Your plan (1)'.toUpperCase()), findsOneWidget);
    expect(find.text('Landmine press'), findsWidgets);
    expect(find.text('Upper chest'), findsWidgets);

    final saved = (await t.runAsync(() => db.catalogue()))!.last;
    expect(saved.name, 'Landmine press');
    expect(saved.isCustom, isTrue);
    expect(saved.category, 'pull');
    expect(saved.equipment, 'Dumbbell');
    expect(muscleInfo('Landmine press').primary, [Muscle.upperChest]);
    expect(muscleInfo('Landmine press').secondary, [Muscle.frontDelt]);
  });

  testWidgets('a name that is taken shows a message', (t) async {
    await openOwnForm(t);
    await t.enterText(
      find.byKey(const Key('custom-name')),
      'barbell bench press',
    );
    await pick(t, 'main', 'upperChest');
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
