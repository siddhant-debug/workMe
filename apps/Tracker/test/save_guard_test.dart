import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/custom_exercise_screen.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/save_failed.dart';
import 'package:tracker/ui/split_builder_screen.dart';

class _Tools implements FileTools {
  _Tools(this.dir);

  final Directory dir;

  @override
  Future<String> documentsFolder() async => dir.path;

  @override
  Future<String> scratchFolder() async => dir.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async => false;

  @override
  Future<String?> pickBackup() async => null;
}

/// Holds back reads while [held] is set, as a slow phone would.
class _SlowReads extends QueryInterceptor {
  Completer<void>? held;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) async {
    await held?.future;
    return executor.runSelect(statement, args);
  }
}

void main() {
  late AppDatabase db;
  late Directory dir;
  late _SlowReads reads;

  setUp(() {
    setCustomMuscles({});
    reads = _SlowReads();
    db = AppDatabase(NativeDatabase.memory().interceptWith(reads));
    dir = Directory.systemTemp.createTempSync('save_guard');
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  /// Opens [screen] over a page with the word "behind".
  Future<void> open(WidgetTester t, Widget screen) async {
    t.view.physicalSize = const Size(1200, 9000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => db.seedCatalogueIfEmpty());
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          fileToolsProvider.overrideWithValue(_Tools(dir)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<Object>(builder: (_) => screen)),
                child: const Text('behind'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('behind'));
    await settle(t);
  }

  /// With [slow], the second tap lands before the first save has read anything.
  Future<void> tapTwice(
    WidgetTester t,
    Finder button, {
    required bool slow,
  }) async {
    final gate = slow ? Completer<void>() : null;
    reads.held = gate;
    await t.tap(button);
    await t.tap(button);
    reads.held = null;
    gate?.complete();
    await settle(t);
  }

  void testTwoTaps(
    String name,
    Future<void> Function(WidgetTester t, bool slow) body,
  ) {
    for (final slow in [false, true]) {
      testWidgets(
        '$name, ${slow ? 'slow' : 'fast'} database',
        (t) => body(t, slow),
      );
    }
  }

  /// Taps Save, goes back and lets the screen close, then lets the save end.
  Future<void> leaveWhileSaving(WidgetTester t, Finder button) async {
    final gate = Completer<void>();
    reads.held = gate;
    await t.tap(button);
    await t.pageBack();
    await t.pumpAndSettle();
    reads.held = null;
    gate.complete();
    await settle(t);
  }

  Future<void> tapOnce(WidgetTester t, Finder button) async {
    await t.tap(button);
    await settle(t);
  }

  /// Makes every [action] on [table] fail, as a full phone would.
  Future<void> breakWrites(WidgetTester t, String action, String table) =>
      t.runAsync(
        () => db.customStatement(
          'CREATE TRIGGER broken BEFORE $action ON $table '
          "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        ),
      );

  Future<void> mendWrites(WidgetTester t) =>
      t.runAsync(() => db.customStatement('DROP TRIGGER broken'));

  Future<T> read<T>(WidgetTester t, Future<T> Function() query) async =>
      (await t.runAsync(query)) as T;

  void expectClosed(Type screen) {
    expect(find.byType(screen), findsNothing);
    expect(find.text('behind'), findsOneWidget);
  }

  void expectNotSaved(WidgetTester t, Type screen) {
    expect(t.takeException(), isNull);
    expect(find.text(notSavedText), findsOneWidget);
    expect(find.byType(screen), findsOneWidget);
  }

  Future<DayPlan> addPlan(WidgetTester t, String name) async {
    await t.runAsync(() async {
      await db.seedCatalogueIfEmpty();
      await db.createPlan(name, [(await db.catalogue()).first.id]);
    });
    return (await read(t, db.allDayPlans)).single;
  }

  Future<List<String>> planNames(WidgetTester t) async => [
    for (final p in await read(t, db.allDayPlans)) p.name,
  ];

  group('Plan editor', () {
    final save = find.widgetWithText(FilledButton, 'Save plan');

    Future<void> fillNew(WidgetTester t) async {
      await t.enterText(find.byKey(const Key('planName')), 'Push A');
      await t.tap(find.text('Barbell bench press'));
      await t.pump();
    }

    testTwoTaps('two quick taps save a new plan once', (t, slow) async {
      await open(t, const PlanBuilderScreen());
      await fillNew(t);
      await tapTwice(t, save, slow: slow);

      expect(t.takeException(), isNull);
      expectClosed(PlanBuilderScreen);
      expect(await planNames(t), ['Push A']);
    });

    testTwoTaps('two quick taps save an edited plan once', (t, slow) async {
      final plan = await addPlan(t, 'Push A');
      await open(t, PlanBuilderScreen(editing: plan));
      await tapTwice(t, save, slow: slow);

      expect(t.takeException(), isNull);
      expectClosed(PlanBuilderScreen);
      expect(await planNames(t), ['Push A']);
    });

    testWidgets('a failed save says so and can be tried again', (t) async {
      await open(t, const PlanBuilderScreen());
      await fillNew(t);
      await breakWrites(t, 'INSERT', 'day_plans');
      await tapOnce(t, save);

      expectNotSaved(t, PlanBuilderScreen);
      expect(await planNames(t), isEmpty);

      await mendWrites(t);
      await tapOnce(t, save);
      expectClosed(PlanBuilderScreen);
      expect(await planNames(t), ['Push A']);
    });

    testWidgets('a failed edit changes neither name nor exercises', (t) async {
      final plan = await addPlan(t, 'Push A');
      final before = await read(t, () => db.exercisesOfPlan(plan.id));
      await open(t, PlanBuilderScreen(editing: plan));
      await t.enterText(find.byKey(const Key('planName')), 'Push B');
      await t.tap(find.text('Incline barbell bench press'));
      await t.pump();
      // The rename goes through; writing the exercises does not.
      await breakWrites(t, 'INSERT', 'day_plan_exercises');
      await tapOnce(t, save);

      expectNotSaved(t, PlanBuilderScreen);
      expect(await planNames(t), ['Push A']);
      expect(await read(t, () => db.exercisesOfPlan(plan.id)), before);
    });

    testWidgets('leaving before the save ends reports no failure', (t) async {
      await open(t, const PlanBuilderScreen());
      await fillNew(t);
      await leaveWhileSaving(t, save);

      expect(t.takeException(), isNull);
      expect(find.text(notSavedText), findsNothing);
      expect(await planNames(t), ['Push A']);
    });

    testWidgets('a name already used leaves Save working', (t) async {
      await addPlan(t, 'Push A');
      await open(t, const PlanBuilderScreen());
      await fillNew(t);
      await tapOnce(t, save);
      expect(
        find.text('A plan with that name already exists.'),
        findsOneWidget,
      );

      await t.enterText(find.byKey(const Key('planName')), 'Push B');
      await t.pump();
      await tapOnce(t, save);
      expectClosed(PlanBuilderScreen);
      expect(await planNames(t), unorderedEquals(['Push A', 'Push B']));
    });
  });

  group('Split editor', () {
    final save = find.widgetWithText(FilledButton, 'Save split');

    Future<DayPlan> openNew(WidgetTester t) async {
      final plan = await addPlan(t, 'Push A');
      await open(t, SplitBuilderScreen(plans: [plan]));
      await t.enterText(find.byKey(const Key('splitName')), 'Upper Lower');
      await t.tap(find.byKey(Key('add-day-${plan.id}')));
      await t.pump();
      return plan;
    }

    Future<List<String>> splitNames(WidgetTester t) async => [
      for (final s in await read(t, db.allSplits)) s.name,
    ];

    testTwoTaps('two quick taps save one split', (t, slow) async {
      await openNew(t);
      await tapTwice(t, save, slow: slow);

      expect(t.takeException(), isNull);
      expectClosed(SplitBuilderScreen);
      expect(await splitNames(t), ['Upper Lower']);
    });

    testTwoTaps('two quick taps save an edited split once', (t, slow) async {
      final plan = await addPlan(t, 'Push A');
      await t.runAsync(
        () => db.saveSplit(name: 'Upper Lower', days: [plan.id]),
      );
      final split = (await read(t, db.allSplits)).single;
      await open(
        t,
        SplitBuilderScreen(
          plans: [plan],
          editing: (
            split: split,
            days: <int?>[plan.id],
            names: <String?>[plan.name],
          ),
        ),
      );
      await tapTwice(t, save, slow: slow);

      expect(t.takeException(), isNull);
      expectClosed(SplitBuilderScreen);
      expect(await splitNames(t), ['Upper Lower']);
    });

    testWidgets('a failed save says so and can be tried again', (t) async {
      await openNew(t);
      await breakWrites(t, 'INSERT', 'split_days');
      await tapOnce(t, save);

      expectNotSaved(t, SplitBuilderScreen);
      expect(await splitNames(t), isEmpty);

      await mendWrites(t);
      // The message covers Save here, so it is closed first.
      await tapOnce(t, find.byIcon(Icons.close).last);
      expect(find.text(notSavedText), findsNothing);
      await tapOnce(t, save);
      expectClosed(SplitBuilderScreen);
      expect(await splitNames(t), ['Upper Lower']);
    });

    testWidgets('a missing name leaves Save working', (t) async {
      await openNew(t);
      await t.enterText(find.byKey(const Key('splitName')), '');
      await tapOnce(t, save);
      expect(find.text('Give the split a name.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('splitName')), 'Upper Lower');
      await tapOnce(t, save);
      expectClosed(SplitBuilderScreen);
      expect(await splitNames(t), ['Upper Lower']);
    });
  });

  group('Own exercise', () {
    final save = find.byKey(const Key('custom-save'));

    Future<void> openFilled(WidgetTester t, String name) async {
      await open(t, const CustomExerciseScreen());
      await t.enterText(find.byKey(const Key('custom-name')), name);
      await t.tap(find.byKey(const Key('custom-main')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('custom-main-lats')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('custom-main')));
      await t.pumpAndSettle();
    }

    Future<List<String>> ownNames(WidgetTester t) async => [
      for (final e in await read(t, db.catalogue))
        if (e.isCustom) e.name,
    ];

    testTwoTaps('two quick taps save one exercise', (t, slow) async {
      await openFilled(t, 'Landmine row');
      await tapTwice(t, save, slow: slow);

      expect(t.takeException(), isNull);
      expectClosed(CustomExerciseScreen);
      expect(await ownNames(t), ['Landmine row']);
    });

    testWidgets('leaving before the save ends reports no failure', (t) async {
      await openFilled(t, 'Landmine row');
      await leaveWhileSaving(t, save);

      expect(t.takeException(), isNull);
      expect(find.text(notSavedText), findsNothing);
      expect(await ownNames(t), ['Landmine row']);
    });

    testWidgets('a failed save says so and can be tried again', (t) async {
      await openFilled(t, 'Landmine row');
      await breakWrites(t, 'INSERT', 'exercises');
      await tapOnce(t, save);

      expectNotSaved(t, CustomExerciseScreen);
      expect(await ownNames(t), isEmpty);

      await mendWrites(t);
      await tapOnce(t, save);
      expectClosed(CustomExerciseScreen);
      expect(await ownNames(t), ['Landmine row']);
    });

    testWidgets('a name already used leaves Save working', (t) async {
      await openFilled(t, 'Barbell bench press');
      await tapOnce(t, save);
      expect(
        find.text('An exercise with that name already exists.'),
        findsOneWidget,
      );

      await t.enterText(find.byKey(const Key('custom-name')), 'Landmine row');
      await t.pump();
      await tapOnce(t, save);
      expectClosed(CustomExerciseScreen);
      expect(await ownNames(t), ['Landmine row']);
    });
  });
}
