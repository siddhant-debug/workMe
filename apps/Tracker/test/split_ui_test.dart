import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

void main() {
  late AppDatabase db;
  late int upper;
  late int lower;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final ex = (await db.catalogue()).first.id;
    upper = await db.createPlan('Upper', [ex]);
    lower = await db.createPlan('Lower', [ex]);
  });
  tearDown(() => db.close());

  Future<void> session(int plan, DateTime at) async {
    final w = await db.startWorkout(plan, at);
    await db.logSet(w, (await db.catalogue()).first.id, 40, 10, at);
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: home)),
      ),
    );
    await settle(t);
  }

  String title(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('today-title'))).data!;

  testWidgets('Today follows the active split, repeats included', (t) async {
    await t.runAsync(() async {
      await db.saveSplit(name: 'UL', days: [upper, lower, upper, lower]);
      await session(upper, DateTime(2026, 12, 13, 9));
      await session(lower, DateTime(2026, 12, 14, 9));
      await session(upper, DateTime(2026, 12, 15, 9));
    });
    await pump(t, TodayView(onStart: () {}));
    expect(title(t), 'Lower');
  });

  testWidgets('Today keeps its place in a plan listed twice', (t) async {
    await t.runAsync(() async {
      await db.saveSplit(name: 'UUL', days: [upper, upper, lower]);
      await session(upper, DateTime(2026, 12, 15, 9));
    });
    await pump(t, TodayView(onStart: () {}));
    // The plan trained longest ago would be Lower.
    expect(title(t), 'Upper');
  });

  testWidgets('a rest day is shown and the next plan can still be started', (
    t,
  ) async {
    await t.runAsync(() async {
      await db.saveSplit(name: 'UL', days: [upper, null, lower]);
      await session(upper, DateTime(2026, 12, 15, 9));
    });
    await pump(t, TodayView(onStart: () {}));
    expect(title(t), 'Rest day');
    expect(find.text('Tomorrow is Lower, with 1 exercise.'), findsOneWidget);
    await t.tap(find.text('Train it today'));
    await settle(t);
    expect(t.widget<WorkoutScreen>(find.byType(WorkoutScreen)).planId, lower);
  });

  testWidgets('a split is built with a rest day and followed', (t) async {
    final semantics = t.ensureSemantics();
    await pump(t, const PlansView());
    await t.tap(find.byKey(const Key('workout-tab-splits')));
    await settle(t);
    await t.tap(find.byKey(const Key('new-split')));
    await settle(t);
    // Without a name or a plan day it says what is missing.
    await t.tap(find.text('Save split'));
    await t.pump();
    expect(find.text('Give the split a name.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('splitName')), 'UL');
    await t.tap(find.text('Save split'));
    await t.pump();
    expect(find.text('Add at least one plan day.'), findsOneWidget);
    for (final key in ['add-day-$upper', 'add-rest', 'add-day-$lower']) {
      await t.tap(find.byKey(Key(key)));
      await t.pump();
    }
    await t.tap(find.byKey(const Key('remove-day-1')));
    await t.pump();
    await t.tap(find.byKey(const Key('add-rest')));
    await t.pump();
    await t.tap(find.text('Save split'));
    await settle(t);
    // The followed split shows its days one by one, in order.
    for (final (i, day) in ['Upper', 'Lower'].indexed) {
      expect(
        find.descendant(
          of: find.byKey(Key('split-day-$i')),
          matching: find.text(day),
        ),
        findsOneWidget,
      );
    }
    // A rest day is a moon, and says Rest to a screen reader.
    expect(
      find.descendant(
        of: find.byKey(const Key('split-day-2')),
        matching: find.byIcon(Icons.bedtime_outlined),
      ),
      findsOneWidget,
    );
    for (final (i, day) in ['Upper', 'Lower', 'Rest'].indexed) {
      expect(find.bySemanticsLabel('Day ${i + 1}, $day'), findsOneWidget);
    }
    semantics.dispose();
    expect(find.byKey(const Key('split-day-3')), findsNothing);
    expect(find.text('Following'), findsOneWidget);
    final saved = await t.runAsync(() async {
      final s = await db.activeSplit();
      return db.daysOfSplit(s!.id);
    });
    expect(saved, [upper, lower, null]);
  });
}
