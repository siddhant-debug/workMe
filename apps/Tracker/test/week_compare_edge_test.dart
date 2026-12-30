import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

import 'support/app_font.dart';

/// Edge cases of picking two weeks and of the screen that compares them.
void main() {
  late AppDatabase db;
  late Map<String, Exercise> byName;
  // Sunday 27 Dec 2026. Its week starts Monday 21 Dec.
  final sunday = DateTime(2026, 12, 27, 18);
  const thisWeek = 'pick-week-2026-12-21';
  const lastWeek = 'pick-week-2026-12-14';

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    byName = {for (final e in await db.catalogue()) e.name: e};
  });
  tearDown(() => db.close());

  int id(String name) => byName[name]!.id;

  Future<int> session(
    DateTime at,
    String plan,
    Map<String, List<(double, int)>> log,
  ) async {
    final planId =
        (await db.allDayPlans()).where((p) => p.name == plan).firstOrNull?.id ??
        await db.createPlan(plan, [id('Pull-ups')]);
    final w = await db.startWorkout(planId, at);
    for (final e in log.entries) {
      for (final (kg, reps) in e.value) {
        await db.logSet(w, id(e.key), kg, reps, at);
      }
    }
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  Future<void> deletePlan(String name) async => db.deletePlan(
    (await db.allDayPlans()).firstWhere((p) => p.name == name).id,
  );

  /// Three workouts in each of the two weeks, so both cards scroll.
  Future<Map<int, int>> threeADay() async {
    final ids = <int, int>{};
    for (final day in [14, 15, 16, 21, 22, 23]) {
      ids[day] = await session(DateTime(2026, 12, day, 12), 'Plan $day', {
        'Face pull': [(day.toDouble(), 10)],
      });
    }
    return ids;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpHistory(
    WidgetTester t, {
    Size size = const Size(390, 8000),
    double textScale = 1,
    DateTime? now,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now ?? sunday),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await settle(t);
  }

  Finder key(String k) => find.byKey(Key(k));
  Finder inside(String k, String text) =>
      find.descendant(of: key(k), matching: find.text(text));
  Finder icon(String k, IconData data) =>
      find.descendant(of: key(k), matching: find.byIcon(data));
  Finder boxIn(String week) =>
      find.descendant(of: key(week), matching: key('week-rows-scroll'));
  double offsetIn(WidgetTester t, String week) => t
      .state<ScrollableState>(
        find.descendant(of: boxIn(week), matching: find.byType(Scrollable)),
      )
      .position
      .pixels;

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.tap(key(k));
    await t.pumpAndSettle();
  }

  Future<void> compare(WidgetTester t, String a, String b) async {
    await tap(t, 'compare-start');
    await tap(t, a);
    await tap(t, b);
    expect(key('compare-total'), findsOneWidget);
  }

  for (final week in [thisWeek, lastWeek]) {
    testWidgets('the rows of $week scroll while picking', (t) async {
      late Map<int, int> ids;
      await t.runAsync(() async => ids = await threeADay());
      // Tall enough for both cards, and short enough for the page to move.
      await pumpHistory(t, size: const Size(390, 1100));
      await tap(t, 'compare-start');
      await t.ensureVisible(boxIn(week));
      await t.pumpAndSettle();
      final first = week == thisWeek ? 21 : 14;
      final top = t.getTopLeft(boxIn(week)).dy;

      await t.drag(boxIn(week), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(offsetIn(t, week), greaterThan(0));
      expect(t.getTopLeft(boxIn(week)).dy, top);
      // A drag is not a tick.
      expect(find.text('Pick two'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);

      // The oldest row is now in view, and tapping it ticks its week.
      await t.tap(key('week-row-${ids[first]}'));
      await t.pumpAndSettle();
      expect(icon(week, Icons.check_circle), findsOneWidget);
      expect(find.text('1 of 2 picked'), findsOneWidget);
      // The box stays where it was scrolled to.
      expect(offsetIn(t, week), greaterThan(0));

      await t.tap(key('week-row-${ids[first]}'));
      await t.pumpAndSettle();
      expect(find.text('Pick two'), findsOneWidget);
    });
  }

  testWidgets('a tickable card with three workouts reads all of them', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    await t.runAsync(threeADay);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    for (final (week, days) in [
      (thisWeek, [21, 22, 23]),
      (lastWeek, [14, 15, 16]),
    ]) {
      final node = t.getSemantics(key(week));
      expect(
        node,
        isSemantics(
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
        ),
      );
      // What is read out: the card's own words and those merged into it.
      final label = node.getSemanticsData().label;
      for (final day in days) {
        expect(label, contains('Plan $day'));
        expect(label, contains('${day * 10} kg'));
      }
      expect(label, contains('3 sessions'));
    }
    handle.dispose();
  });

  testWidgets('two deleted plans are one Workout line', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 14, 12), 'Old push', {
        'Face pull': [(10, 10)],
      });
      await session(DateTime(2026, 12, 15, 12), 'Old pull', {
        'Smith machine row': [(20, 10)],
      });
      await session(DateTime(2026, 12, 21, 12), 'Old push', {
        'Face pull': [(15, 10)],
      });
      await deletePlan('Old push');
      await deletePlan('Old pull');
    });
    await pumpHistory(t);
    await compare(t, lastWeek, thisWeek);
    expect(inside('compare-plan-Workout', 'Workout'), findsOneWidget);
    expect(inside('compare-plan-Workout', '300 kg → 150 kg'), findsOneWidget);
    expect(inside('compare-plan-Workout', '−150 kg'), findsOneWidget);
    expect(find.textContaining('Old '), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('weeks with no exercise in common', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 14, 12), 'Push Day', {
        'Incline dumbbell press': [(10, 10)],
      });
      await session(DateTime(2026, 12, 21, 12), 'Legs', {
        'Face pull': [(20, 12)],
      });
    });
    await pumpHistory(t);
    await compare(t, lastWeek, thisWeek);
    expect(
      find.text(
        'No exercises in both weeks, so totals only show how much you did.',
      ),
      findsOneWidget,
    );
    expect(find.text('Same exercises'), findsNothing);
    expect(inside('only-older', 'Incline dumbbell press'), findsOneWidget);
    expect(inside('only-newer', 'Face pull'), findsOneWidget);
    // More kg, but not a gain over anything.
    final change = t.widget<Text>(key('compare-change'));
    expect(change.style!.color, Tokens.onHero);
  });

  testWidgets('bodyweight-only weeks have no volume to divide by', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 14, 12), 'Home', {
        'Pull-ups': [(0, 8), (0, 6)],
      });
      await session(DateTime(2026, 12, 21, 12), 'Home', {
        'Pull-ups': [(0, 10), (0, 9)],
      });
    });
    await pumpHistory(t);
    await compare(t, lastWeek, thisWeek);
    expect(t.widget<Text>(key('compare-change')).data, '0 kg');
    expect(inside('compare-older', '0 kg'), findsOneWidget);
    expect(inside('compare-newer', '0 kg'), findsOneWidget);
    expect(inside('compare-total', '14 → 19'), findsOneWidget);
    expect(inside('compare-total', 'Volume'), findsNothing);
    expect(inside('compare-plan-Home', '0 kg → 0 kg'), findsOneWidget);
    expect(inside('compare-plan-Home', 'same'), findsOneWidget);
    expect(
      find.textContaining('1 exercise in both weeks: 0 kg.'),
      findsOneWidget,
    );
    expect(key('compare-exercise-${id('Pull-ups')}'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('this week unticks from its heading and stays on History', (
    t,
  ) async {
    await t.runAsync(threeADay);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    // The heading, not a row.
    for (var i = 0; i < 2; i++) {
      await t.tap(
        find.descendant(of: key(thisWeek), matching: find.byType(Icon)),
      );
      await t.pumpAndSettle();
    }
    expect(find.text('Pick two'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(key('compare-latest'), findsOneWidget);
    expect(key('compare-total'), findsNothing);
  });

  testWidgets('weeks on both sides of new year', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 21, 12), 'Push Day', {
        'Face pull': [(10, 10)],
      });
      // One week, two years.
      for (final at in [DateTime(2026, 12, 31, 12), DateTime(2027, 1, 1, 12)]) {
        await session(at, 'Push Day', {
          'Face pull': [(20, 10)],
        });
      }
      await session(DateTime(2027, 1, 5, 12), 'Push Day', {
        'Face pull': [(30, 10)],
      });
    });
    await pumpHistory(t, now: DateTime(2027, 1, 6, 18));
    await compare(t, 'pick-week-2026-12-21', 'pick-week-2026-12-28');
    expect(inside('compare-older', 'Week of 21 Dec 2026'), findsOneWidget);
    // The week before this one, though it starts in the other year.
    expect(inside('compare-newer', 'Last week'), findsOneWidget);
    expect(inside('compare-newer', '400 kg'), findsOneWidget);
    expect(inside('compare-total', '1 → 2'), findsNWidgets(2));
    await tap(t, 'compare-back');

    await compare(t, 'pick-week-2027-01-04', 'pick-week-2026-12-21');
    expect(inside('compare-older', 'Week of 21 Dec 2026'), findsOneWidget);
    expect(inside('compare-newer', 'This week'), findsOneWidget);
  });

  testWidgets('long week names read inside a sentence', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2025, 12, 8, 12), 'Push Day', {
        'Face pull': [(10, 10)],
      });
      await session(DateTime(2026, 12, 7, 12), 'Legs', {
        'Smith machine row': [(20, 10)],
      });
    });
    await pumpHistory(t);
    await compare(t, 'pick-week-2025-12-08', 'pick-week-2026-12-07');
    expect(find.text('Only in the week of 8 Dec 2025'), findsOneWidget);
    expect(find.text('Only in the week of 7 Dec'), findsOneWidget);
    expect(
      inside('compare-plan-Push Day', 'only in the week of 8 Dec 2025'),
      findsOneWidget,
    );
  });

  const long =
      'Legs, triceps, shoulders and everything else that was left over '
      'from the rest of the week';
  const unbroken = 'Supercalifragilisticexpialidociousupperbodyday';

  for (final scale in [1.0, 2.0, 3.0]) {
    testWidgets('320x568 at text size $scale: nothing overflows', (t) async {
      await t.runAsync(() async {
        for (final (day, kg) in [(14, 100.0), (21, 22222.5)]) {
          await session(DateTime(2026, 12, day, 12), long, {
            'Incline dumbbell press': [(kg, 100), (kg, 100), (kg, 100)],
          });
          await session(DateTime(2026, 12, day + 1, 12), unbroken, {
            'Pull-ups': [(0, 8)],
          });
          await session(DateTime(2026, 12, day + 2, 12), 'Only $day', {
            day == 14 ? 'Smith machine row' : 'Face pull': [(kg, 10)],
          });
        }
      });
      await pumpHistory(t, size: const Size(320, 568), textScale: scale);
      await tap(t, 'compare-start');
      expect(t.takeException(), isNull);
      await tap(t, 'compare-latest');
      expect(t.takeException(), isNull);

      final page = find.byType(Scrollable).first;
      for (final target in [
        key('compare-older'),
        key('compare-newer'),
        key('compare-plan-$long'),
        key('compare-plan-$unbroken'),
        key('compare-plan-Only 14'),
        key('compare-exercise-${id('Incline dumbbell press')}'),
        key('only-older'),
        key('only-newer'),
      ]) {
        await t.scrollUntilVisible(target, 100, scrollable: page);
        await t.pumpAndSettle();
        final rect = t.getRect(target);
        expect(rect.left, greaterThanOrEqualTo(0), reason: '$target');
        expect(rect.right, lessThanOrEqualTo(320), reason: '$target');
        expect(t.takeException(), isNull, reason: '$target');
      }
      // Whole plan names, nothing cut off.
      for (final p in t.renderObjectList<RenderParagraph>(
        find.byType(RichText),
      )) {
        expect(p.didExceedMaxLines, isFalse, reason: p.text.toPlainText());
      }
    });
  }
}
