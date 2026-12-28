import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/today_view.dart';

void main() {
  late AppDatabase db;
  late int pushId;
  late int pullId;
  late List<Exercise> pushEx;
  late List<Exercise> pullEx;

  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    pushEx = all.take(2).toList();
    pullEx = all.skip(2).take(1).toList();
    pushId = await db.createPlan('Push', pushEx.map((e) => e.id).toList());
    pullId = await db.createPlan('Pull', pullEx.map((e) => e.id).toList());
  });
  tearDown(() => db.close());

  /// A push session by default.
  Future<void> session(
    DateTime at,
    List<int> reps, {
    int? plan,
    Exercise? ex,
  }) async {
    final w = await db.startWorkout(plan ?? pushId, at);
    for (final r in reps) {
      await db.logSet(w, (ex ?? pushEx.first).id, 40, r, at);
    }
  }

  Future<void> pumpToday(WidgetTester t, {VoidCallback? onStart}) async {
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
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: TodayView(onStart: onStart ?? () {})),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  testWidgets('header shows the date and no streak line', (t) async {
    await t.runAsync(() async {
      for (var d = 7; d <= 11; d++) {
        await session(DateTime(2026, 12, d, 9), [10]);
      }
    });
    await pumpToday(t);
    expect(find.text('Wednesday, 16 December'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
    expect(find.textContaining('streak'), findsNothing);
    expect(find.textContaining('days trained'), findsNothing);
  });

  testWidgets('the whole month, with a tick on each day trained', (t) async {
    await t.runAsync(() async {
      // Last month, two weeks ago and this week.
      await session(DateTime(2026, 11, 30, 9), [10]);
      await session(DateTime(2026, 12, 2, 9), [10]);
      await session(DateTime(2026, 12, 14, 9), [10]);
    });
    await pumpToday(t);
    Finder day(int n) => find.byKey(Key('day-$n'));
    Finder tickOn(int n) =>
        find.descendant(of: day(n), matching: find.byIcon(Icons.check));
    for (var n = 1; n <= 31; n++) {
      expect(day(n), findsOneWidget);
      expect(tickOn(n), n == 2 || n == 14 ? findsOneWidget : findsNothing);
    }
    expect(day(32), findsNothing);
    // 1 December 2026 is a Tuesday: the second column, under the 7th and 8th.
    expect(t.getCenter(day(1)).dx, t.getCenter(day(8)).dx);
    expect(t.getCenter(day(7)).dx, lessThan(t.getCenter(day(1)).dx));
  });

  testWidgets('counts sessions this week against the goal of 5', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 14, 9), [10]);
      await session(DateTime(2026, 12, 15, 9), [10]);
      // Last week does not count.
      await session(DateTime(2026, 12, 10, 9), [10]);
    });
    await pumpToday(t);
    expect(find.text('2 of 5'), findsOneWidget);
  });

  testWidgets('shows this week\'s volume and the 8+ rep share', (t) async {
    // 40 kg x (10 + 9 + 6 + 8) = 1,320 kg; 3 of 4 sets have 8+ reps.
    await t.runAsync(() => session(DateTime(2026, 12, 14, 9), [10, 9, 6, 8]));
    await pumpToday(t);
    expect(
      find.text('1,320 kg moved, 75% of sets at 8+ reps'),
      findsOneWidget,
    );
  });

  testWidgets('no sets yet shows zero volume and no share', (t) async {
    await pumpToday(t);
    expect(find.text('0 of 5'), findsOneWidget);
    expect(find.textContaining('kg moved'), findsNothing);
    expect(find.text('No sets logged this week'), findsOneWidget);
  });

  testWidgets('week row lists Monday to Sunday', (t) async {
    await pumpToday(t);
    expect(find.text('M'), findsOneWidget);
    expect(find.text('T'), findsNWidgets(2));
    expect(find.text('W'), findsOneWidget);
    expect(find.text('F'), findsOneWidget);
    expect(find.text('S'), findsNWidgets(2));
  });

  testWidgets('the day card suggests the plan trained longest ago', (t) async {
    await t.runAsync(() => session(DateTime(2026, 12, 14, 9), [10]));
    await pumpToday(t);
    // Push was trained, Pull never, so Pull is next.
    expect(
      t.widget<Text>(find.byKey(const Key('today-title'))).data,
      'Pull',
    );
    expect(find.text('Beat last time'), findsOneWidget);
    expect(find.text(pullEx.first.name), findsOneWidget);
  });

  testWidgets('rows show the last session and the target', (t) async {
    await t.runAsync(() async {
      await session(
        DateTime(2026, 12, 1, 9),
        [10, 10, 10],
        plan: pullId,
        ex: pullEx.first,
      );
      await session(DateTime(2026, 12, 14, 9), [10]);
    });
    await pumpToday(t);
    expect(find.text('Last 40×10, 40×10, 40×10'), findsOneWidget);
    // 3 x 10 reached: +2.5 kg and back to 8 reps.
    expect(find.text('42.5×8'), findsOneWidget);
  });

  testWidgets('Start workout opens the suggested plan', (t) async {
    await pumpToday(t);
    await t.tap(find.byKey(const Key('start-workout')));
    await t.pumpAndSettle();
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
    // Nothing trained yet, so the first plan (Push, 2 exercises) comes up.
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
  });

  testWidgets('with no plans, the button opens the plan builder', (t) async {
    await t.runAsync(() async {
      await db.customStatement('DELETE FROM day_plan_exercises');
      await db.customStatement('DELETE FROM day_plans');
    });
    await pumpToday(t);
    expect(find.text('No plans yet'), findsOneWidget);
    expect(find.text('Build your first plan'), findsOneWidget);
    await t.tap(find.byKey(const Key('start-workout')));
    await t.pumpAndSettle();
    expect(find.byType(PlanBuilderScreen), findsOneWidget);
  });
}
