import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late List<int> ids;
  late int plan;
  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ids = [
      await db.addCustomExercise(
        name: longName,
        category: ExerciseCategory.push,
        equipment: 'Dumbbell',
        muscles: (primary: [Muscle.upperChest], secondary: []),
      ),
      for (final e in (await db.catalogue()).take(4)) e.id,
    ];
    plan = await db.createPlan(longName, ids);
  });
  tearDown(() => db.close());

  /// Seven sets of 102.5×12 for each of [exercises].
  Future<int> session(
    DateTime at, {
    int exercises = 5,
    bool finish = true,
  }) async {
    final w = await db.startWorkout(plan, at);
    for (final id in ids.take(exercises)) {
      for (var i = 0; i < 7; i++) {
        await db.logSet(w, id, 102.5, 12, at);
      }
    }
    if (finish) await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  Future<void> pumpHistory(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1,
  }) async {
    t.view.physicalSize = size;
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text),
              padding: const EdgeInsets.only(top: 40),
            ),
            child: child!,
          ),
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Finder key(String k) => find.byKey(Key(k));
  String total(WidgetTester t) => t.widget<Text>(key('week-total')).data!;

  Future<void> reach(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Mid screen: the top lies under the status bar.
    await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
    await t.pumpAndSettle();
  }

  testWidgets('an empty week is one line, not a 0 card', (t) async {
    await t.runAsync(() => session(DateTime(2026, 12, 8, 9), exercises: 1));
    await pumpHistory(t);
    expect(key('week-none'), findsOneWidget);
    expect(key('week-total'), findsNothing);
    expect(find.text('0 sessions'), findsNothing);
    expect(find.textContaining('0% of last week'), findsNothing);
    // Last week's box stays, with its kg.
    expect(find.text('Last week'), findsOneWidget);
    expect(find.text('8,610 kg · 1 session'), findsOneWidget);
  });

  testWidgets('an unfinished session counts and shows only its date', (
    t,
  ) async {
    await t.runAsync(
      () => session(DateTime(2026, 12, 16, 9), exercises: 1, finish: false),
    );
    await pumpHistory(t);
    expect(total(t), '8,610 kg');
    expect(find.text('1 session'), findsOneWidget);
    expect(find.text('8,610 kg · Wed 16 Dec'), findsOneWidget);
  });

  testWidgets('the session page lists every set of every exercise', (t) async {
    late int w;
    await t.runAsync(() async {
      w = await session(DateTime(2026, 12, 16, 9));
    });
    await pumpHistory(t, size: const Size(1200, 8000));
    expect(find.text('102.5×12'), findsNothing);
    await t.tap(key('session-row-$w'));
    await t.pumpAndSettle();
    expect(find.text('102.5×12'), findsNWidgets(35));
  });

  testWidgets('while picking, the bar stays on top', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 15, 9));
      await session(DateTime(2026, 12, 16, 9));
    });
    await pumpHistory(t, size: const Size(390, 8000));
    await t.tap(key('compare-start'));
    await t.pumpAndSettle();
    expect(key('compare-start'), findsNothing);
    // Below the status bar.
    expect(
      t.getTopLeft(find.text('Pick two')).dy,
      greaterThanOrEqualTo(40),
    );
    t.view.physicalSize = const Size(390, 667);
    await t.pumpAndSettle();
    final y = t.getTopLeft(key('compare-cancel')).dy;
    await t.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await t.pumpAndSettle();
    expect(t.getTopLeft(key('compare-cancel')).dy, y);
  });

  for (final (size, text) in [
    for (final s in phones)
      for (final x in textScales) (s, x),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}×${size.height.toInt()} at $text', (
      t,
    ) async {
      late int older;
      late int newer;
      await t.runAsync(() async {
        older = await session(DateTime(2026, 12, 7, 9));
        newer = await session(DateTime(2026, 12, 16, 9));
        // A second plan, so the tabs show.
        final other = await db.createPlan('Arms', [ids.first]);
        final w = await db.startWorkout(other, DateTime(2026, 11, 2, 9));
        await db.logSet(w, ids.first, 20, 10, DateTime(2026, 11, 2, 9));
        // Three bars in the week card.
        await session(DateTime(2026, 12, 15, 9), exercises: 1);
        await session(DateTime(2026, 12, 14, 9), exercises: 1);
      });
      await pumpHistory(t, size: size, text: text);
      expectInside(t, key('week-total'), size);
      expectInside(t, key('week-ahead'), size);
      expectTapTarget(t, key('compare-start'));
      final menu = find.descendant(
        of: key('session-row-$newer'),
        // The button's whole tap area, not the smaller circle drawn in it.
        matching: find.byType(IconButton),
      );
      await reach(t, key('session-row-$newer'));
      expectInside(t, key('session-row-$newer'), size);
      expectTapTarget(t, menu);
      // Its page, and back.
      await t.tapAt(
        t.getTopLeft(key('session-row-$newer')) + const Offset(40, 24),
      );
      await t.pumpAndSettle();
      expectInside(t, key('session-total'), size);
      expectInside(t, key('session-compare'), size);
      expectTapTarget(t, find.byTooltip('Back'));
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('Back'));
      await t.pumpAndSettle();
      await reach(t, key('session-row-$older'));
      await t.drag(find.byType(Scrollable).first, const Offset(0, 20000));
      await t.pumpAndSettle();
      await t.tap(key('compare-start'));
      await t.pumpAndSettle();
      expectTapTarget(t, key('compare-cancel'));
      // The long-named plan; its start is what stays in view.
      await t.ensureVisible(key('plan-tab-1'));
      await t.pumpAndSettle();
      await t.tapAt(t.getTopLeft(key('plan-tab-1')) + const Offset(20, 20));
      await t.pumpAndSettle();
      expectTapTarget(t, key('compare-latest'));
      expectInside(t, key('compare-latest'), size);
      expect(t.takeException(), isNull);
      await reach(t, key('pick-session-$newer'));
      expect(t.takeException(), isNull);
      await t.tap(key('compare-cancel'));
      await t.pumpAndSettle();
    });
  }
}
