import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

import 'support/app_font.dart';

void main() {
  late AppDatabase db;
  late Map<String, Exercise> byName;
  final now = DateTime(2026, 12, 27, 18);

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

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpHistory(
    WidgetTester t, {
    Size size = const Size(1200, 8000),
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

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.tap(key(k));
    await t.pumpAndSettle();
  }

  late int push21;
  late int push24;
  late int pull22;

  Future<void> threeSessions() async {
    push21 = await session(DateTime(2026, 12, 21, 12), 'Push Day', {
      'Incline dumbbell press': [(12.5, 10), (15, 7), (15, 7)],
      'Cable crossover': [(10, 10)],
      'Barbell bench press': [(10, 10)],
    });
    pull22 = await session(DateTime(2026, 12, 22, 12), 'Pull day', {
      'Smith machine row': [(60, 10)],
    });
    push24 = await session(DateTime(2026, 12, 24, 12), 'Push Day', {
      'Incline dumbbell press': [(12.5, 10), (15, 10), (15, 10), (15, 8)],
      'Pec deck fly': [(25, 10)],
      'Face pull': [(20, 12)],
    });
  }

  Future<void> open(WidgetTester t, int a, int b) async {
    await tap(t, 'compare-start');
    await tap(t, 'pick-session-$a');
    await tap(t, 'pick-session-$b');
  }

  testWidgets('no Compare button until two sessions have sets', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 21), 'A', {
        'Hammer curl': [(10, 10)],
      });
      await session(DateTime(2026, 12, 22), 'Empty', {});
    });
    await pumpHistory(t);
    expect(key('compare-start'), findsNothing);
  });

  testWidgets('a session without sets cannot be ticked', (t) async {
    late int empty;
    await t.runAsync(() async {
      await threeSessions();
      empty = await session(DateTime(2026, 12, 25), 'Empty', {});
    });
    await pumpHistory(t);
    await tap(t, 'compare-start');
    expect(inside('pick-session-$empty', 'No sets'), findsOneWidget);
    await tap(t, 'pick-session-$empty');
    expect(find.text('Pick two'), findsOneWidget);
  });

  testWidgets('tick, untick, keep through a filter, cancel', (t) async {
    await t.runAsync(threeSessions);
    await pumpHistory(t);
    expect(find.byIcon(Icons.more_horiz), findsNWidgets(3));
    await tap(t, 'compare-start');
    expect(find.byIcon(Icons.more_horiz), findsNothing);

    await tap(t, 'pick-session-$push21');
    expect(find.text('1 of 2 picked'), findsOneWidget);
    await tap(t, 'pick-session-$push21');
    expect(find.text('Pick two'), findsOneWidget);

    await tap(t, 'pick-session-$push21');
    await t.tap(key('plan-tab-2'));
    await t.pumpAndSettle();
    expect(key('pick-session-$push21'), findsNothing);
    expect(find.text('1 of 2 picked'), findsOneWidget);
    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tap(t, 'compare-cancel');
    expect(find.byIcon(Icons.more_horiz), findsNWidgets(3));
    expect(key('compare-start'), findsOneWidget);
  });

  testWidgets('one tap compares the last two of the chosen kind', (t) async {
    await t.runAsync(threeSessions);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    // Two different plans say nothing, so All has no shortcut.
    expect(key('compare-latest'), findsNothing);
    await t.tap(key('plan-tab-2'));
    await t.pumpAndSettle();
    expect(key('compare-latest'), findsNothing); // only one pull session
    await t.tap(key('plan-tab-1'));
    await t.pumpAndSettle();
    expect(inside('compare-latest', 'Last 2'), findsOneWidget);
    await tap(t, 'compare-latest');
    expect(inside('compare-older', 'Mon 21 Dec'), findsOneWidget);
    expect(inside('compare-newer', 'Thu 24 Dec'), findsOneWidget);
    expect(find.text('Incline dumbbell press'), findsOneWidget);
  });

  testWidgets('a long plan name keeps the pick bar on one line', (t) async {
    await t.runAsync(() async {
      await loadAppFont();
      for (final day in [21, 24]) {
        await session(DateTime(2026, 12, day, 12), 'Legs and triceps', {
          'Face pull': [(20, 12)],
        });
      }
      await session(DateTime(2026, 12, 22, 12), 'Pull day', {
        'Smith machine row': [(60, 10)],
      });
    });
    await pumpHistory(t, size: const Size(390, 844));
    await tap(t, 'compare-start');
    await t.tap(key('plan-tab-1'));
    await t.pumpAndSettle();
    final title = t.getCenter(find.text('Pick two sessions')).dy;
    expect(t.getCenter(key('compare-latest')).dy, closeTo(title, 1));
    expect(t.getCenter(key('compare-cancel')).dy, closeTo(title, 1));
  });

  testWidgets('the older is on the left whichever is tapped first', (t) async {
    await t.runAsync(threeSessions);
    await pumpHistory(t);
    await open(t, push24, push21);
    // One plan for both: named once, in the heading.
    expect(inside('compare-total', 'Push Day, total volume'), findsOneWidget);
    expect(inside('compare-older', 'Mon 21 Dec'), findsOneWidget);
    expect(inside('compare-newer', 'Thu 24 Dec'), findsOneWidget);

    // 5 sets and 44 reps became 6 sets and 60.
    expect(inside('compare-total', '1 set and 16 reps more'), findsOneWidget);
    // Incline went 335 to 545 kg. The workouts went 535 to 1,035 kg.
    expect(inside('compare-older', '535 kg'), findsOneWidget);
    expect(inside('compare-newer', '1,035 kg'), findsOneWidget);
    expect(inside('compare-total', '+500 kg'), findsOneWidget);
    expect(find.textContaining('is the same'), findsNothing);
    final card = 'compare-exercise-${id('Incline dumbbell press')}';
    expect(inside(card, 'Volume 335 → 545 kg (+63%)'), findsOneWidget);
    // The badge: the best set went up.
    final gain = t.widget<Text>(inside(card, '+3 reps').first);
    expect(gain.style!.color, Tokens.accent);
    // Exercises done in only one of the two are not listed.
    expect(find.text('Cable crossover'), findsNothing);
    expect(find.text('Face pull'), findsNothing);

    // Back in History, picking is over.
    await tap(t, 'compare-back');
    expect(key('compare-start'), findsOneWidget);
    expect(key('compare-cancel'), findsNothing);
  });

  testWidgets('nothing in common still opens, and says so', (t) async {
    await t.runAsync(threeSessions);
    await pumpHistory(t);
    await open(t, push21, pull22);
    expect(
      find.text(
        'No exercises in both workouts, so totals only show how much you did.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('unfinished, deleted plan, same day', (t) async {
    late int a;
    late int b;
    await t.runAsync(() async {
      a = await session(DateTime(2026, 12, 24, 9, 5), 'Morning', {
        'Hammer curl': [(10, 10)],
      });
      b = await session(DateTime(2026, 12, 24, 18, 30), 'Evening', {
        'Hammer curl': [(10, 9)],
      }, finish: false);
      final plan = (await db.allDayPlans()).firstWhere(
        (p) => p.name == 'Morning',
      );
      await db.deletePlan(plan.id);
    });
    await pumpHistory(t);
    await open(t, a, b);
    expect(inside('compare-older', 'Workout'), findsOneWidget);
    expect(inside('compare-older', 'Thu 24 Dec, 09:05'), findsOneWidget);
    expect(inside('compare-older', 'not finished'), findsNothing);
    expect(inside('compare-newer', 'not finished'), findsOneWidget);
    final lost = t.widget<Text>(
      inside('compare-exercise-${id('Hammer curl')}', '−1 rep').first,
    );
    expect(lost.style!.color, Tokens.down);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('fits a small phone at text size $scale', (t) async {
      await t.runAsync(threeSessions);
      await pumpHistory(t, size: const Size(320, 640), textScale: scale);
      await tap(t, 'compare-start');
      for (final s in [push24, push21]) {
        // From the margin: the week's rows scroll on their own.
        for (var i = 0; i < 50; i++) {
          if (key('pick-session-$s').evaluate().isNotEmpty) break;
          await t.dragFrom(const Offset(5, 500), const Offset(0, -200));
          await t.pump();
        }
        await t.ensureVisible(key('pick-session-$s'));
        await t.pumpAndSettle();
        // Near the top: with large text a card is taller than the screen.
        await t.tapAt(
          t.getTopLeft(key('pick-session-$s')) + const Offset(30, 30),
        );
        await t.pumpAndSettle();
      }
      expect(find.text('Compare'), findsOneWidget);
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(
        key('compare-exercise-${id('Incline dumbbell press')}'),
        200,
        scrollable: list,
      );
      await t.drag(list, const Offset(0, -20000));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('ticks are readable by a screen reader', (t) async {
    final handle = t.ensureSemantics();
    await t.runAsync(threeSessions);
    await pumpHistory(t);
    await tap(t, 'compare-start');
    expect(
      t.getSemantics(key('pick-session-$push21')),
      isSemantics(hasCheckedState: true, isChecked: false, hasTapAction: true),
    );
    await tap(t, 'pick-session-$push21');
    expect(
      t.getSemantics(key('pick-session-$push21')),
      isSemantics(hasCheckedState: true, isChecked: true),
    );
    handle.dispose();
  });
}
