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

  Future<void> log(
    DateTime at,
    Exercise ex,
    double kg,
    List<int> reps, {
    int? into,
  }) async {
    final w = await db.startWorkout(into ?? plan, at);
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

  /// The list, then a tap on the row of [ex]: its own screen.
  Future<void> pumpDetail(WidgetTester t, Exercise ex) async {
    await pumpProgress(t);
    await t.tap(find.byKey(Key('progress-row-${ex.id}')));
    await settle(t);
  }

  testWidgets('nothing logged yet', (t) async {
    await pumpProgress(t);
    expect(find.byKey(const Key('progress-empty')), findsOneWidget);
    expect(find.text('Your line starts here'), findsOneWidget);
  });

  testWidgets('the list shows the most recently trained exercise first', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 5, 9), other, 20, [10]);
      await log(DateTime(2026, 12, 11, 9), bench, 50, [6]);
    });
    await pumpProgress(t);
    final benchRow = t.getTopLeft(find.byKey(Key('progress-row-${bench.id}')));
    final otherRow = t.getTopLeft(find.byKey(Key('progress-row-${other.id}')));
    expect(benchRow.dy, lessThan(otherRow.dy));
    expect(find.text('50×6'), findsOneWidget);
    expect(find.text('20×10'), findsOneWidget);
  });

  testWidgets('a row opens the exercise, back returns to the list', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), bench, 50, [6]);
    });
    await pumpDetail(t, bench);
    expect(find.byKey(const Key('detail-title')), findsOneWidget);
    expect(find.byKey(const Key('progress-chart')), findsOneWidget);
    await t.tap(find.byKey(const Key('detail-back')));
    await settle(t);
    expect(find.byKey(const Key('detail-title')), findsNothing);
    expect(find.byKey(Key('progress-row-${bench.id}')), findsOneWidget);
  });

  group('overview by group', () {
    late Exercise pull;
    late Exercise legs;

    late int back;

    setUp(() async {
      final all = await db.catalogue();
      pull = all.firstWhere((e) => e.muscle == 'Back');
      legs = all.firstWhere((e) => e.muscle == 'Quads');
      bench = all.firstWhere((e) => e.muscle == 'Chest');
      back = await db.createPlan('Back', [pull.id]);
    });

    Future<void> logThree(WidgetTester t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 4, 9), bench, 50, [8]);
        await log(DateTime(2026, 12, 11, 9), bench, 55, [8]);
        await log(DateTime(2026, 12, 5, 9), pull, 40, [10], into: back);
        await log(DateTime(2026, 12, 12, 9), legs, 80, [8]);
      });
      await pumpProgress(t);
    }

    testWidgets('All groups by body part, in order', (t) async {
      // A group has a header once a lift of it has two sessions.
      await t.runAsync(() async {
        await log(DateTime(2026, 11, 28, 9), pull, 40, [10], into: back);
        await log(DateTime(2026, 11, 29, 9), legs, 80, [8]);
      });
      await logThree(t);
      final chestAt = t.getTopLeft(find.byKey(const Key('section-chest')));
      final backAt = t.getTopLeft(find.byKey(const Key('section-back')));
      final legsAt = t.getTopLeft(find.byKey(const Key('section-legs')));
      expect(chestAt.dy, lessThan(backAt.dy));
      expect(backAt.dy, lessThan(legsAt.dy));
    });

    testWidgets('a plan tab lists only that plan, without headers', (t) async {
      await logThree(t);
      await t.tap(find.byKey(const Key('plan-tab-2')));
      await t.pumpAndSettle();
      expect(find.byKey(Key('progress-row-${pull.id}')), findsOneWidget);
      expect(find.byKey(Key('progress-row-${bench.id}')), findsNothing);
      expect(find.byKey(Key('progress-row-${legs.id}')), findsNothing);
      expect(find.byKey(const Key('section-back')), findsNothing);
      await t.tap(find.byKey(const Key('plan-tab-0')));
      await t.pumpAndSettle();
      expect(find.byKey(Key('progress-row-${bench.id}')), findsOneWidget);
    });

    testWidgets('the row shows the change over the range', (t) async {
      await logThree(t);
      expect(find.text('+5 kg'), findsOneWidget); // bench 50 -> 55
      expect(find.text('1 session each'), findsOneWidget); // pull and legs
    });

    /// The overview after two sessions, a week apart.
    Future<void> twoBench(
      WidgetTester t,
      (double, List<int>) first,
      (double, List<int>) last,
    ) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 4, 9), bench, first.$1, first.$2);
        await log(DateTime(2026, 12, 11, 9), bench, last.$1, last.$2);
      });
      await pumpProgress(t);
    }

    testWidgets('same weight and reps reads "same"', (t) async {
      await twoBench(t, (50, [8]), (50, [8]));
      expect(find.text('same'), findsOneWidget);
    });

    testWidgets('same weight, more reps in the best set, reads the gain', (
      t,
    ) async {
      await twoBench(t, (15, [7, 7]), (15, [10, 10, 8]));
      expect(find.text('+3 reps'), findsOneWidget);
      expect(
        t.widget<Text>(find.text('+3 reps')).style!.color,
        Tokens.accent,
      );
    });

    testWidgets('one rep fewer reads "−1 rep"', (t) async {
      await twoBench(t, (50, [9]), (50, [8]));
      expect(find.text('−1 rep'), findsOneWidget);
      expect(t.widget<Text>(find.text('−1 rep')).style!.color, Tokens.down);
    });

    testWidgets('a weight change is shown in kg, whatever the reps', (t) async {
      await twoBench(t, (50, [10]), (52.5, [6]));
      expect(find.text('+2.5 kg'), findsOneWidget);
    });

    testWidgets('an exercise outside the range is hidden and counted', (
      t,
    ) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 11, 9), bench, 55, [8]);
        await log(DateTime(2026, 6, 5, 9), pull, 40, [10]);
      });
      await pumpProgress(t);
      expect(find.byKey(Key('progress-row-${pull.id}')), findsNothing);
      expect(
        find.text('1 more exercise not trained in this range.'),
        findsOneWidget,
      );
      await t.tap(find.byKey(const Key('range-menu')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('range-1Y')));
      await t.pumpAndSettle();
      expect(find.byKey(Key('progress-row-${pull.id}')), findsOneWidget);
      expect(find.byKey(const Key('hidden-note')), findsNothing);
    });

    testWidgets('a plan with nothing in the range says so', (t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 11, 9), bench, 55, [8]);
        await log(DateTime(2026, 6, 5, 9), pull, 40, [10], into: back);
      });
      await pumpProgress(t);
      await t.tap(find.byKey(const Key('plan-tab-2')));
      await t.pumpAndSettle();
      expect(find.text('Nothing logged in Back in this range.'), findsOneWidget);
    });
  });

  testWidgets('every past session is listed, newest first, whatever the range', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2025, 11, 3, 9), bench, 40, [10]);
      await log(DateTime(2026, 12, 4, 9), bench, 50, [10, 7, 7]);
      await log(DateTime(2026, 12, 8, 9), bench, 52.5, [6]);
    });
    await pumpDetail(t, bench);
    // The 2025 session is outside 3M but still listed.
    expect(find.text('Mon 3 Nov 2025'), findsOneWidget);
    expect(find.text('40×10'), findsOneWidget);
    expect(find.text('50×10'), findsOneWidget);
    expect(find.text('50×7'), findsNWidgets(2));
    expect(
      t.getTopLeft(find.text('Tue 8 Dec')).dy,
      lessThan(t.getTopLeft(find.text('Fri 4 Dec')).dy),
    );
    // Also listed when the range holds no session at all.
    await t.tap(find.text('1W'));
    await settle(t);
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byKey(const Key('history-card')), findsOneWidget);
  });

  testWidgets('tiles: best set, est. 1RM and volume of the range', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench, 50, [6, 6, 6]);
      await log(DateTime(2026, 12, 11, 9), bench, 52.5, [6]);
    });
    await pumpDetail(t, bench);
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
    await pumpDetail(t, bench);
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
    await pumpDetail(t, bench);
    expect(find.text('52.5×10'), findsOneWidget);
    expect(
      find.text('Keep 52.5 kg and aim for 10 reps on every set.'),
      findsOneWidget,
    );
  });

  testWidgets('overload card: 3 x 10 adds 2.5 kg and restarts at 8', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), bench, 50, [10, 10, 10]);
    });
    await pumpDetail(t, bench);
    expect(find.text('52.5×8'), findsOneWidget);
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
    await pumpDetail(t, other);
    expect(find.text('20 kg × 8'), findsOneWidget);
    expect(find.text('50 kg × 6'), findsNothing);
  });

  testWidgets('cable exercises add 5 kg on the card', (t) async {
    final cable = (await db.catalogue()).firstWhere(
      (e) => e.equipment == 'Cable',
    );
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), cable, 35, [10, 10, 10]);
    });
    await pumpDetail(t, cable);
    expect(find.text('40×8'), findsOneWidget);
    expect(
      find.text('You hit 3 × 10 at 35 kg. Add 5 kg and restart at 8 reps.'),
      findsOneWidget,
    );
  });

  testWidgets('a long value does not overflow', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 11, 9), bench, 102.5, [12]);
    });
    await pumpDetail(t, bench);
    expect(find.text('102.5 kg × 12'), findsOneWidget);
    expect(t.takeException(), isNull);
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
      await pumpDetail(t, bench);
    }

    Future<void> scrollToCard(WidgetTester t) async {
      await t.ensureVisible(find.byKey(const Key('weekly-card')));
      await t.pumpAndSettle();
    }

    testWidgets('starts on this week, volume', (t) async {
      await twoWeeks(t);
      await scrollToCard(t);
      expect(find.text('Per week, Mon to Sun'), findsOneWidget);
      expect(text(t, 'weekly-readout'), '900 kg');
      expect(text(t, 'weekly-when'), 'Week of 14 Dec, so far');
      expect(
        text(t, 'weekly-summary'),
        'This week so far 900 kg. Last week 1,500 kg in total. '
        'Average of the weeks you trained: 1,500 kg.',
      );
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('sets and sessions read the same way', (t) async {
      await twoWeeks(t);
      await scrollToCard(t);
      await t.tap(find.byKey(const Key('metric-sets')));
      await t.pump();
      expect(
        text(t, 'weekly-summary'),
        'This week so far 2 sets. Last week 3 sets in total. '
        'Average of the weeks you trained: 3 sets.',
      );
      await t.tap(find.byKey(const Key('metric-sessions')));
      await t.pump();
      expect(
        text(t, 'weekly-summary'),
        'This week so far 1 session. Last week 1 session in total. '
        'Average of the weeks you trained: 1 session.',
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
      expect(find.text('This week, day by day'), findsOneWidget);
      expect(find.byKey(const Key('weekly-bar-6')), findsOneWidget);
      expect(find.byKey(const Key('weekly-bar-7')), findsNothing);
      // No day chosen: the week. Tuesday has the session.
      expect(text(t, 'weekly-readout'), '900 kg');
      expect(text(t, 'weekly-when'), 'This week, 1 session');
      // Today is Wednesday: nothing yet.
      await t.tap(find.byKey(const Key('weekly-bar-2')));
      await t.pump();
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

    testWidgets('a week off reads 0, with the average of the others', (t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 1, 9), bench, 50, [10]);
        await log(DateTime(2026, 12, 15, 9), bench, 50, [8]);
      });
      await pumpDetail(t, bench);
      await scrollToCard(t);
      expect(
        text(t, 'weekly-summary'),
        'This week so far 400 kg. Last week 0 kg in total. '
        'Average of the weeks you trained: 500 kg.',
      );
    });

    testWidgets('a range with only one week still draws', (t) async {
      await t.runAsync(() async {
        await log(DateTime(2026, 12, 15, 9), bench, 50, [10]);
      });
      await pumpDetail(t, bench);
      await scrollToCard(t);
      expect(text(t, 'weekly-readout'), '500 kg');
      expect(
        text(t, 'weekly-summary'),
        'This week so far 500 kg. Last week 0 kg in total.',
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
    expect(find.text('BW×8'), findsOneWidget);
  });
}
