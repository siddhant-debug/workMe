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
    // No Push, Pull or Legs to pick: the muscle says enough.
    expect(find.byKey(const Key('custom-category')), findsNothing);
    await t.tap(find.byKey(const Key('custom-equipment')));
    await t.pumpAndSettle();
    await t.tap(find.text('Dumbbell').last);
    await t.pumpAndSettle();
    await pick(t, 'main', 'upperChest');
    // Front delts is filled in already, so one tap takes it off.
    await pick(t, 'helping', 'frontDelt');

    await t.tap(find.byKey(const Key('custom-save')));
    await settle(t);

    // Back on the builder with the new exercise already picked.
    expect(find.text('Your plan (1)'), findsOneWidget);
    expect(find.text('Landmine press'), findsWidgets);
    expect(find.text('Upper chest'), findsWidgets);

    final saved = (await t.runAsync(() => db.catalogue()))!.last;
    expect(saved.name, 'Landmine press');
    expect(saved.isCustom, isTrue);
    expect(saved.category, 'push');
    expect(saved.equipment, 'Dumbbell');
    expect(muscleInfo('Landmine press').primary, [Muscle.upperChest]);
    expect(muscleInfo('Landmine press').secondary, [
      Muscle.lowerChest,
      Muscle.tricepsLong,
      Muscle.tricepsLateral,
      Muscle.tricepsMedial,
    ]);
  });

  const note = 'Filled in for you. Change if needed.';

  testWidgets('helping muscles are filled in from the main one', (t) async {
    await openOwnForm(t);
    expect(find.text(note), findsNothing);
    await pick(t, 'main', 'sideDelt');
    expect(find.text(note), findsOneWidget);
    expect(find.text('Traps'), findsOneWidget);

    // A new main muscle refills them.
    await pick(t, 'main', 'sideDelt');
    await pick(t, 'main', 'glutes');
    expect(find.text('Traps'), findsNothing);
    expect(find.text('Hamstrings (outer), Hamstrings (inner)'), findsOneWidget);
  });

  testWidgets('helping muscles you changed are left alone', (t) async {
    await openOwnForm(t);
    await pick(t, 'main', 'sideDelt');
    await pick(t, 'helping', 'traps');
    await pick(t, 'helping', 'abs');
    expect(find.text(note), findsNothing);

    await pick(t, 'main', 'glutes');
    expect(find.text('Abs'), findsOneWidget);
    expect(find.textContaining('Hamstrings'), findsNothing);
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

  Future<void> showCustom(WidgetTester t) async {
    final chip = find.text('Custom', skipOffstage: false);
    await t.ensureVisible(chip);
    await t.pumpAndSettle();
    await t.tap(chip);
    await t.pumpAndSettle();
  }

  const none = "You haven't made any exercises yet.";

  testWidgets('the Custom tab is empty until you make one', (t) async {
    await openBuilder(t);
    await showCustom(t);
    expect(find.text(none), findsOneWidget);
    expect(find.text('Barbell bench press'), findsNothing);
    expect(find.byKey(const Key('add-own-exercise')), findsOneWidget);
  });

  testWidgets('the Custom tab lists only your own exercises', (t) async {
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
    await showCustom(t);
    expect(find.text('Mine'), findsOneWidget);
    expect(find.text('Barbell bench press'), findsNothing);
    expect(find.text(none), findsNothing);
    expect(find.byTooltip('Muscles for Mine'), findsOneWidget);
    expect(find.byTooltip('Delete Mine'), findsOneWidget);
  });

  testWidgets('after making one, Custom is open with it ticked', (t) async {
    await openOwnForm(t);
    await t.enterText(find.byKey(const Key('custom-name')), 'Landmine press');
    await pick(t, 'main', 'upperChest');
    await t.tap(find.byKey(const Key('custom-save')));
    await settle(t);
    expect(find.text('Barbell bench press'), findsNothing);
    expect(find.text('Your plan (1)'), findsOneWidget);
    // Once in "Your plan", once in the list under it.
    expect(find.text('Landmine press'), findsNWidgets(2));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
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
