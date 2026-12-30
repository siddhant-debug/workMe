import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/widgets/plan_tabs_row.dart';

import 'support/app_font.dart';

/// Picking two weeks on History, and the screen that compares them.
void main() {
  late AppDatabase db;
  late Map<String, Exercise> byName;
  // Sunday 27 Dec 2026. Its week starts Monday 21 Dec.
  final now = DateTime(2026, 12, 27, 18);
  const thisWeek = 'pick-week-2026-12-21';
  const lastWeek = 'pick-week-2026-12-14';
  const weekBefore = 'pick-week-2026-12-07';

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
    Map<String, List<(double, int)>> log, {
    bool finish = true,
  }) async {
    final planId =
        (await db.allDayPlans()).where((p) => p.name == plan).firstOrNull?.id ??
        await db.createPlan(plan, [id('Pull-ups')]);
    final w = await db.startWorkout(planId, at);
    for (final e in log.entries) {
      for (final (kg, reps) in e.value) {
        await db.logSet(w, id(e.key), kg, reps, at);
      }
    }
    if (finish) await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  late int push21;
  late int push14;

  /// Last week: Push 100 kg, Pull 600 kg. This week: Push 150 kg, Legs 240 kg.
  Future<void> twoWeeks() async {
    push14 = await session(DateTime(2026, 12, 14, 12), 'Push Day', {
      'Incline dumbbell press': [(10, 10)],
    });
    await session(DateTime(2026, 12, 15, 12), 'Pull day', {
      'Smith machine row': [(60, 10)],
    });
    push21 = await session(DateTime(2026, 12, 21, 12), 'Push Day', {
      'Incline dumbbell press': [(15, 10)],
    });
    await session(DateTime(2026, 12, 22, 12), 'Legs', {
      'Face pull': [(20, 12)],
    });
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

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.tap(key(k));
    await t.pumpAndSettle();
  }

  testWidgets('weeks are tickable only while picking', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    expect(key(thisWeek), findsNothing);
    expect(key(lastWeek), findsNothing);
    await tap(t, 'compare-start');
    expect(icon(thisWeek, Icons.circle_outlined), findsOneWidget);
    expect(icon(lastWeek, Icons.circle_outlined), findsOneWidget);
    expect(find.text('Pick two'), findsOneWidget);
    await tap(t, 'compare-cancel');
    expect(key(thisWeek), findsNothing);
    expect(find.byIcon(Icons.circle_outlined), findsNothing);
  });

  testWidgets('last week against this week', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    expect(find.text('1 of 2 picked'), findsOneWidget);
    expect(icon(lastWeek, Icons.check_circle), findsOneWidget);
    await tap(t, thisWeek);

    // Week headings, not a session's name and date.
    expect(inside('compare-older', 'Last week'), findsOneWidget);
    expect(inside('compare-newer', 'This week'), findsOneWidget);
    expect(inside('compare-older', '700 kg'), findsOneWidget);
    expect(inside('compare-newer', '390 kg'), findsOneWidget);
    expect(find.textContaining('not finished'), findsNothing);

    for (final label in ['Sessions', 'Sets', 'Reps']) {
      expect(inside('compare-total', label), findsOneWidget);
    }
    expect(inside('compare-total', '2 → 2'), findsNWidgets(2));
    expect(
      find.textContaining('1 exercise in both weeks: +50 kg.'),
      findsOneWidget,
    );
    expect(find.textContaining('Other exercises: −360 kg.'), findsOneWidget);

    expect(find.text('By plan'), findsOneWidget);
    expect(inside('compare-plan-Push Day', '100 kg → 150 kg'), findsOneWidget);
    expect(inside('compare-plan-Push Day', '+50 kg'), findsOneWidget);
    expect(inside('compare-plan-Legs', '– → 240 kg'), findsOneWidget);
    expect(inside('compare-plan-Legs', 'only this week'), findsOneWidget);
    expect(inside('compare-plan-Pull day', '600 kg → –'), findsOneWidget);
    expect(inside('compare-plan-Pull day', 'only last week'), findsOneWidget);

    final card = 'compare-exercise-${id('Incline dumbbell press')}';
    expect(inside(card, '100 → 150 kg'), findsOneWidget);
    expect(inside('only-older', 'Only last week'), findsOneWidget);
    expect(inside('only-older', 'Smith machine row'), findsOneWidget);
    expect(inside('only-newer', 'Only this week'), findsOneWidget);
    expect(inside('only-newer', 'Face pull'), findsOneWidget);
    // Only workouts get the free choice of two exercises.
    expect(key('compare-pick'), findsNothing);

    await tap(t, 'compare-back');
    expect(key('compare-start'), findsOneWidget);
    expect(key('compare-cancel'), findsNothing);
  });

  testWidgets('the older week is first whichever is ticked first', (t) async {
    await t.runAsync(() async {
      await twoWeeks();
      await session(DateTime(2026, 12, 7, 12), 'Push Day', {
        'Incline dumbbell press': [(10, 5)],
      }, finish: false);
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, thisWeek);
    await tap(t, weekBefore);
    expect(inside('compare-older', 'Week of 7 Dec'), findsOneWidget);
    expect(inside('compare-newer', 'This week'), findsOneWidget);
    expect(inside('compare-older', 'workout not finished'), findsOneWidget);
    expect(inside('compare-newer', 'workout not finished'), findsNothing);
    expect(inside('only-newer', 'Only this week'), findsOneWidget);
    expect(inside('compare-plan-Legs', 'only this week'), findsOneWidget);
  });

  testWidgets('sessions count as on the week cards', (t) async {
    await t.runAsync(() async {
      await twoWeeks();
      await session(DateTime(2026, 12, 23, 12), 'Push Day', {});
    });
    await pumpHistory(t);
    expect(find.text('3 sessions'), findsOneWidget);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    await tap(t, thisWeek);
    expect(inside('compare-total', '2 → 3'), findsOneWidget);
  });

  testWidgets('an open workout without sets leaves no note', (t) async {
    await t.runAsync(() async {
      await twoWeeks();
      await session(DateTime(2026, 12, 23, 12), 'Push Day', {}, finish: false);
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    await tap(t, thisWeek);
    expect(find.textContaining('not finished'), findsNothing);
  });

  testWidgets('a week of another year says the year', (t) async {
    await t.runAsync(() async {
      await twoWeeks();
      await session(DateTime(2025, 12, 8, 12), 'Push Day', {
        'Incline dumbbell press': [(10, 5)],
      });
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, 'pick-week-2025-12-08');
    await tap(t, lastWeek);
    expect(inside('compare-older', 'Week of 8 Dec 2025'), findsOneWidget);
  });

  testWidgets('ticking a week twice unticks it', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    await tap(t, lastWeek);
    expect(find.text('Pick two'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNothing);
  });

  testWidgets('a row on the week card ticks the week', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await t.tap(key('week-row-$push14'));
    await t.pumpAndSettle();
    expect(icon(lastWeek, Icons.check_circle), findsOneWidget);
  });

  testWidgets('after a week, sessions cannot be ticked', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    await tap(t, 'pick-session-$push21');
    expect(find.text('1 of 2 picked'), findsOneWidget);
    expect(key('compare-older'), findsNothing);
    expect(icon('pick-session-$push21', Icons.check_circle), findsNothing);
  });

  testWidgets('after a session, weeks cannot be ticked', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, 'pick-session-$push21');
    await tap(t, thisWeek);
    await tap(t, lastWeek);
    expect(find.text('1 of 2 picked'), findsOneWidget);
    expect(key('compare-older'), findsNothing);
    expect(icon(lastWeek, Icons.check_circle), findsNothing);
    // Unticking the session gives the weeks back.
    await tap(t, 'pick-session-$push21');
    await tap(t, lastWeek);
    expect(icon(lastWeek, Icons.check_circle), findsOneWidget);
  });

  testWidgets('plan tabs pick sessions only', (t) async {
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    await tap(t, lastWeek);
    await t.tap(
      find.descendant(
        of: find.byType(PlanTabsRow),
        matching: find.text('Push Day'),
      ),
    );
    await t.pumpAndSettle();
    expect(key(lastWeek), findsNothing);
    expect(key(thisWeek), findsNothing);
    // The week is let go, so the sessions can be ticked.
    expect(find.text('Pick two sessions'), findsOneWidget);
    expect(inside('compare-latest', 'Last 2'), findsOneWidget);
    await tap(t, 'pick-session-$push21');
    expect(find.text('1 of 2 picked'), findsOneWidget);
  });

  testWidgets('one tap compares the last two weeks with sets', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 7, 12), 'Push Day', {
        'Incline dumbbell press': [(10, 5)],
      });
      await session(DateTime(2026, 12, 14, 12), 'Push Day', {
        'Incline dumbbell press': [(10, 10)],
      });
      // This week's only workout has no sets.
      await session(DateTime(2026, 12, 21, 12), 'Push Day', {});
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    expect(inside(thisWeek, 'No sets'), findsOneWidget);
    await tap(t, thisWeek);
    expect(find.text('Pick two'), findsOneWidget);
    expect(inside('compare-latest', 'Last 2 weeks'), findsOneWidget);
    await tap(t, 'compare-latest');
    expect(inside('compare-older', 'Week of 7 Dec'), findsOneWidget);
    expect(inside('compare-newer', 'Last week'), findsOneWidget);
  });

  testWidgets('one week has no shortcut', (t) async {
    await t.runAsync(() async {
      for (final day in [21, 22]) {
        await session(DateTime(2026, 12, day, 12), 'Push Day', {
          'Face pull': [(20, 12)],
        });
      }
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    expect(key('compare-latest'), findsNothing);
  });

  testWidgets('a week card is a checkbox to a screen reader', (t) async {
    final handle = t.ensureSemantics();
    await t.runAsync(twoWeeks);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    for (final week in [thisWeek, lastWeek]) {
      expect(
        t.getSemantics(key(week)),
        isSemantics(
          hasCheckedState: true,
          isChecked: false,
          hasTapAction: true,
        ),
      );
    }
    await tap(t, thisWeek);
    expect(
      t.getSemantics(key(thisWeek)),
      isSemantics(hasCheckedState: true, isChecked: true),
    );
    await tap(t, thisWeek);
    await tap(t, 'pick-session-$push21');
    expect(
      t.getSemantics(key(lastWeek)),
      isSemantics(hasEnabledState: true, isEnabled: false),
    );
    handle.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('fits a small phone at text size $scale', (t) async {
      await t.runAsync(() async {
        await twoWeeks();
        await session(DateTime(2026, 12, 23, 12), 'Legs and triceps and more', {
          'Face pull': [(20, 12)],
        });
      });
      await pumpHistory(t, size: const Size(320, 640), textScale: scale);
      await tap(t, 'compare-start');
      await tap(t, 'compare-latest');
      expect(key('compare-older'), findsOneWidget);
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(
        key('compare-plan-Legs and triceps and more'),
        200,
        scrollable: list,
      );
      await t.scrollUntilVisible(key('only-newer'), 200, scrollable: list);
      expect(t.takeException(), isNull);
    });
  }
}
