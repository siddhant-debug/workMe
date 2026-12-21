import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

void main() {
  late AppDatabase db;
  late Exercise push;
  late int plan;
  late int workout;
  late List<SetEntry> sets;

  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    push = (await db.catalogue(category: ExerciseCategory.push)).first;
    plan = await db.createPlan('Push day', [push.id]);
    final at = DateTime(2026, 12, 15, 9);
    workout = await db.startWorkout(plan, at);
    await db.logSet(workout, push.id, 40, 10, at);
    await db.logSet(workout, push.id, 40, 9, at);
    await db.finishWorkout(workout, at.add(const Duration(minutes: 50)));
    sets = await db.setsOf(workout, push.id);
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> openEditor(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await settle(t);
    await t.tap(find.byTooltip('Options for Push day session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit session'));
    await settle(t);
  }

  testWidgets('the menu opens an editor that lists every set', (t) async {
    await openEditor(t);
    expect(find.text('Edit session'), findsOneWidget);
    expect(find.text(push.name), findsOneWidget);
    expect(find.byKey(Key('set-${sets[0].id}-weight')), findsOneWidget);
    expect(find.byKey(Key('set-${sets[1].id}-weight')), findsOneWidget);
    expect(find.text('40'), findsNWidgets(2));
  });

  testWidgets('weight and reps steppers save straight away', (t) async {
    await openEditor(t);
    await t.tap(find.byKey(Key('set-${sets[0].id}-weight-up')));
    await settle(t);
    await t.tap(find.byKey(Key('set-${sets[1].id}-reps-up')));
    await settle(t);
    await t.tap(find.byKey(Key('set-${sets[1].id}-reps-up')));
    await settle(t);
    await t.tap(find.byKey(Key('set-${sets[0].id}-reps-down')));
    await settle(t);

    final now = (await t.runAsync(() => db.setsOf(workout, push.id)))!;
    expect(now[0].weightKg, 42.5);
    expect(now[0].reps, 9);
    expect(now[1].weightKg, 40);
    expect(now[1].reps, 11);
    expect(find.text('42.5'), findsOneWidget);
  });

  testWidgets('weight stops at zero and reps at one', (t) async {
    await openEditor(t);
    for (var i = 0; i < 20; i++) {
      await t.tap(find.byKey(Key('set-${sets[0].id}-weight-down')));
      await t.tap(find.byKey(Key('set-${sets[0].id}-reps-down')));
    }
    await settle(t);
    final now = (await t.runAsync(() => db.setsOf(workout, push.id)))!;
    expect(now[0].weightKg, 0);
    expect(now[0].reps, 1);
  });

  testWidgets('deleting a set renumbers the rest', (t) async {
    await openEditor(t);
    await t.tap(find.byKey(Key('set-${sets[0].id}-delete')));
    await settle(t);
    final now = (await t.runAsync(() => db.setsOf(workout, push.id)))!;
    expect(now.length, 1);
    expect(now.single.id, sets[1].id);
    expect(now.single.setIndex, 1);
    expect(find.byKey(Key('set-${sets[0].id}-weight')), findsNothing);
  });

  testWidgets('deleting the last set removes the session and goes back', (
    t,
  ) async {
    await openEditor(t);
    await t.tap(find.byKey(Key('set-${sets[0].id}-delete')));
    await settle(t);
    await t.tap(find.byKey(Key('set-${sets[1].id}-delete')));
    await settle(t);
    expect(find.text('Edit session'), findsNothing);
    expect(find.text('No sessions yet'), findsOneWidget);
    final h = (await t.runAsync(() => db.history()))!;
    expect(h, isEmpty);
  });

  testWidgets('going back shows the edited numbers in history', (t) async {
    await openEditor(t);
    await t.tap(find.byKey(Key('set-${sets[0].id}-weight-up')));
    await settle(t);
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(find.text('Edit session'), findsNothing);
    expect(find.textContaining('42.5'), findsWidgets);
  });
}
