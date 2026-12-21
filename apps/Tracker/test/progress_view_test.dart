import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/progress_view.dart';

void main() {
  late AppDatabase db;
  late Exercise bench;
  late Exercise other;
  late int plan;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    bench = all[0];
    other = all[1];
    plan = await db.createPlan('Push', [bench.id, other.id]);
  });
  tearDown(() => db.close());

  Future<void> log(DateTime at, Exercise ex, double kg, List<int> reps) async {
    final w = await db.startWorkout(plan, at);
    for (final r in reps) {
      await db.logSet(w, ex.id, kg, r, at);
    }
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpProgress(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 4000);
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
          home: const Scaffold(body: ProgressView()),
        ),
      ),
    );
    await settle(t);
  }

  testWidgets('nothing logged yet', (t) async {
    await pumpProgress(t);
    expect(find.text('Log a workout to see your progress.'), findsOneWidget);
  });

  testWidgets('shows the most recently trained exercise first', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 5, 9), other, 20, [10]);
      await log(DateTime(2026, 12, 11, 9), bench, 50, [6]);
    });
    await pumpProgress(t);
    expect(
      find.descendant(
        of: find.byKey(const Key('exercise-picker')),
        matching: find.text(bench.name),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tiles: best set, est. 1RM and volume of the range', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench, 50, [6, 6, 6]);
      await log(DateTime(2026, 12, 11, 9), bench, 52.5, [6]);
    });
    await pumpProgress(t);
    expect(find.byKey(const Key('progress-chart')), findsOneWidget);
    expect(find.text('52.5 kg × 6'), findsOneWidget); // best set
    expect(find.text('63 kg'), findsOneWidget); // 52.5 x (1 + 6 / 30)
    expect(find.text('1,215 kg'), findsOneWidget); // 900 + 315
  });

  testWidgets('range chips change what is counted', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 6, 10, 9), bench, 40, [10]);
      await log(DateTime(2026, 12, 11, 9), bench, 50, [6]);
    });
    await pumpProgress(t);
    expect(find.text('300 kg'), findsOneWidget); // 3M: only December
    await t.tap(find.text('1Y'));
    await settle(t);
    expect(find.text('700 kg'), findsOneWidget);
    await t.tap(find.text('1M'));
    await settle(t);
    expect(find.text('300 kg'), findsOneWidget);
  });

  testWidgets('no session in the range', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 6, 10, 9), bench, 40, [10]);
    });
    await pumpProgress(t);
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byKey(const Key('progress-chart')), findsNothing);
  });

  testWidgets('overload card: keep the weight and aim for 10', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), bench, 52.5, [8, 9, 8]);
    });
    await pumpProgress(t);
    expect(find.text('52.5 kg × 10'), findsOneWidget);
    expect(
      find.text('Keep 52.5 kg and aim for 10 reps on every set.'),
      findsOneWidget,
    );
  });

  testWidgets('overload card: 3 x 10 adds 2.5 kg and restarts at 8', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), bench, 50, [10, 10, 10]);
    });
    await pumpProgress(t);
    expect(find.text('52.5 kg × 8'), findsOneWidget);
    expect(
      find.text('You hit 3 × 10 at 50 kg. Add 2.5 kg and restart at 8 reps.'),
      findsOneWidget,
    );
  });

  testWidgets('the picker switches exercise', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 5, 9), other, 20, [8]);
      await log(DateTime(2026, 12, 11, 9), bench, 50, [6]);
    });
    await pumpProgress(t);
    expect(find.text('50 kg × 6'), findsOneWidget);

    await t.tap(find.byKey(const Key('exercise-picker')));
    await t.pumpAndSettle();
    await t.tap(find.text(other.name).last);
    await settle(t);
    expect(find.text('20 kg × 8'), findsOneWidget);
    expect(find.text('50 kg × 6'), findsNothing);
  });

  group('weekly card', () {
    String text(WidgetTester t, String key) =>
        t.widget<Text>(find.byKey(Key(key))).data!;

    // Week of 7 Dec: 1,500 kg in 3 sets. Week of 14 Dec: 900 kg in 2 sets.
    Future<void> twoWeeks(WidgetTester t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 8, 9), bench, 50, [10, 10, 10]);
        await log(DateTime(2026, 12, 15, 9), bench, 50, [10, 8]);
      });
      await pumpProgress(t);
    }

    Future<void> scrollToCard(WidgetTester t) async {
      await t.ensureVisible(find.byKey(const Key('weekly-card')));
      await t.pumpAndSettle();
    }

    testWidgets('starts on this week, volume', (t) async {
      await twoWeeks(t);
      await scrollToCard(t);
      expect(find.text('PER WEEK, MON TO SUN'), findsOneWidget);
      expect(text(t, 'weekly-readout'), '900 kg');
      expect(text(t, 'weekly-when'), 'Week of 14 Dec, so far');
      expect(
        text(t, 'weekly-summary'),
        'This week 900 kg vs 1,500 kg last week (-40%). '
        'Average of the weeks you trained: 1,500 kg.',
      );
    });

    testWidgets('3M shows 13 weeks, tapping a bar shows that week', (t) async {
      await twoWeeks(t);
      await scrollToCard(t);
      expect(find.byKey(const Key('weekly-bar-12')), findsOneWidget);
      expect(find.byKey(const Key('weekly-bar-13')), findsNothing);
      await t.tap(find.byKey(const Key('weekly-bar-11')));
      await t.pump();
      expect(text(t, 'weekly-readout'), '1,500 kg');
      expect(text(t, 'weekly-when'), 'Week of 7 Dec');
    });

    testWidgets('metric chips switch to sets and sessions', (t) async {
      await twoWeeks(t);
      await scrollToCard(t);
      await t.tap(find.byKey(const Key('metric-sets')));
      await t.pump();
      expect(text(t, 'weekly-readout'), '2 sets');
      await t.tap(find.byKey(const Key('metric-sessions')));
      await t.pump();
      expect(text(t, 'weekly-readout'), '1 session');
    });

    testWidgets('1W shows the days of this week', (t) async {
      await twoWeeks(t);
      await t.tap(find.text('1W'));
      await settle(t);
      await scrollToCard(t);
      expect(find.text('THIS WEEK, DAY BY DAY'), findsOneWidget);
      expect(find.byKey(const Key('weekly-bar-6')), findsOneWidget);
      expect(find.byKey(const Key('weekly-bar-7')), findsNothing);
      // Today is Wednesday: nothing yet. Tuesday has the session.
      expect(text(t, 'weekly-readout'), '0 kg');
      expect(text(t, 'weekly-when'), 'Wed 16 Dec (today)');
      await t.tap(find.byKey(const Key('weekly-bar-1')));
      await t.pump();
      expect(text(t, 'weekly-readout'), '900 kg');
      expect(
        text(t, 'weekly-summary'),
        'This week so far 900 kg over 1 session.',
      );
    });

    testWidgets('a range with only one week still draws', (t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 15, 9), bench, 50, [10]);
      });
      await pumpProgress(t);
      await scrollToCard(t);
      expect(text(t, 'weekly-readout'), '500 kg');
      expect(
        text(t, 'weekly-summary'),
        'This week 500 kg vs 0 kg last week.',
      );
    });
  });

  testWidgets('a bodyweight exercise reads BW', (t) async {
    final pullUps = (await db.catalogue()).firstWhere(
      (e) => e.name == 'Pull-ups',
    );
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), pullUps, 0, [8]);
    });
    await pumpProgress(t);
    expect(find.text('BW × 8'), findsOneWidget);
  });
}
