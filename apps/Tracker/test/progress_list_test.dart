// The redesigned Progress list: hero, sections, baseline, and its layout.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/progress_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late Exercise bench;
  late Exercise pull;
  late Exercise pullUps;
  late int plan;
  late int pullPlan;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    bench = all.firstWhere((e) => e.name == 'Barbell bench press');
    pull = all.firstWhere((e) => e.category == 'pull');
    pullUps = all.firstWhere((e) => e.name == 'Pull-ups');
    plan = await db.createPlan('Push', [bench.id]);
    pullPlan = await db.createPlan('Pull', [pull.id]);
  });
  tearDown(() => db.close());

  Future<void> log(DateTime at, int exercise, double kg, int reps) async {
    final w = await db.startWorkout(exercise == pull.id ? pullPlan : plan, at);
    await db.logSet(w, exercise, kg, reps, at);
  }

  /// A session [days] before now.
  Future<void> ago(int days, int exercise, double kg, int reps) =>
      log(now.subtract(Duration(days: days)), exercise, kg, reps);

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(1200, 4000),
    double text = 1,
    Widget home = const Scaffold(body: ProgressView()),
  }) async {
    t.view.physicalSize = size;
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
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await settle(t);
  }

  Future<void> choose(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
  }

  String heroCount(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('lifts-up'))).data!;

  testWidgets('every range counts its own lifts and names itself', (t) async {
    final ids = [for (final e in (await db.catalogue()).take(5)) e.id];
    await t.runAsync(() async {
      // Lift i has both sessions inside range i and every longer one.
      for (final (i, days) in [5, 20, 60, 150, 300].indexed) {
        await ago(days + 1, ids[i], 40, 8);
        await ago(days, ids[i], 45, 8);
      }
    });
    await pump(t);
    for (final (range, caption, count) in [
      ('3M', 'All lifts, past 3 months', '3 lifts up'),
      ('1W', 'All lifts, this week', '1 lift up'),
      ('1M', 'All lifts, past month', '2 lifts up'),
      ('6M', 'All lifts, past 6 months', '4 lifts up'),
      // The first session ever, 301 days ago, is inside the year.
      ('1Y', 'All lifts, since 18 Feb', '5 lifts up'),
    ]) {
      if (range != '3M') {
        await choose(t, find.byKey(const Key('range-menu')));
        await choose(t, find.byKey(Key('range-$range')));
      }
      expect(find.text(caption), findsOneWidget, reason: range);
      expect(heroCount(t), count, reason: range);
    }
    // All five are in the card, in a list of their own.
    Finder lifts() =>
        find.byWidgetPredicate((w) => '${w.key}'.contains('hero-lift-'));
    expect(lifts(), findsNWidgets(5));
    expect(find.byKey(const Key('lifts-scroll')), findsOneWidget);
  });

  testWidgets('many lifts up scroll inside the card', (t) async {
    final ids = [for (final e in (await db.catalogue()).take(12)) e.id];
    await t.runAsync(() async {
      for (final (i, id) in ids.indexed) {
        await ago(8, id, 40, 8);
        await ago(1, id, 41.0 + i, 8);
      }
    });
    await pump(t, size: const Size(390, 844));
    final box = find.byKey(const Key('lifts-scroll'));
    // Three rows and part of the next, however many there are.
    expect(t.getSize(box).height, lessThan(260));
    // The smallest gain is last in the list, out of sight.
    final last = find.byKey(Key('hero-lift-${ids.first}'));
    expect(t.getTopLeft(last).dy, greaterThan(t.getBottomLeft(box).dy));
    final top = t.getTopLeft(box).dy;
    await t.drag(box, const Offset(0, -2000));
    await t.pumpAndSettle();
    expect(
      t.getBottomLeft(last).dy,
      lessThanOrEqualTo(t.getBottomLeft(box).dy + 0.5),
    );
    // The page itself stayed where it was.
    expect(t.getTopLeft(box).dy, top);
    expect(t.takeException(), isNull);
  });

  testWidgets('three lifts up need no list of their own', (t) async {
    final ids = [for (final e in (await db.catalogue()).take(3)) e.id];
    await t.runAsync(() async {
      for (final id in ids) {
        await ago(8, id, 40, 8);
        await ago(1, id, 45, 8);
      }
    });
    await pump(t);
    expect(find.byKey(const Key('lifts-scroll')), findsNothing);
    expect(
      find.byWidgetPredicate((w) => '${w.key}'.contains('hero-lift-')),
      findsNWidgets(3),
    );
  });

  testWidgets('the hero follows the group', (t) async {
    await t.runAsync(() async {
      await ago(8, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
      await ago(9, pull.id, 40, 8);
      await ago(2, pull.id, 40, 8);
    });
    await pump(t);
    expect(heroCount(t), '1 lift up');
    expect(find.byKey(Key('hero-lift-${bench.id}')), findsOneWidget);
    expect(find.text('50×8 → 55×8'), findsOneWidget);
    await choose(t, find.byKey(const Key('plan-tab-2')));
    expect(find.text('Pull, since 7 Dec'), findsOneWidget);
    expect(heroCount(t), 'No lifts up yet');
    expect(find.byKey(Key('hero-lift-${bench.id}')), findsNothing);
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(find.text('Push, since 8 Dec'), findsOneWidget);
    expect(heroCount(t), '1 lift up');
  });

  Future<void> range(WidgetTester t, String r) async {
    await choose(t, find.byKey(const Key('range-menu')));
    await choose(t, find.byKey(Key('range-$r')));
  }

  testWidgets('a history shorter than the range says since when', (t) async {
    await t.runAsync(() async {
      await ago(25, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
    });
    await pump(t);
    expect(find.text('All lifts, since 21 Nov'), findsOneWidget);
    for (final r in ['1M', '6M', '1Y']) {
      await range(t, r);
      expect(find.text('All lifts, since 21 Nov'), findsOneWidget, reason: r);
    }
    await range(t, '1W');
    expect(find.text('All lifts, this week'), findsOneWidget);
  });

  testWidgets('"since" is the first session ever, not the first in range', (
    t,
  ) async {
    await t.runAsync(() async {
      await ago(100, bench.id, 45, 8);
      await ago(8, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
    });
    await pump(t);
    expect(find.text('All lifts, past 3 months'), findsOneWidget);
    await range(t, '1M');
    expect(find.text('All lifts, past month'), findsOneWidget);
    await range(t, '6M');
    expect(find.text('All lifts, since 7 Sep'), findsOneWidget);
  });

  testWidgets('"since" looks only at the exercises of the tab', (t) async {
    await t.runAsync(() async {
      await ago(200, pull.id, 40, 8);
      await ago(1, pull.id, 40, 8);
      await ago(25, bench.id, 50, 8);
    });
    await pump(t);
    expect(find.text('All lifts, past 3 months'), findsOneWidget);
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(find.text('Push, since 21 Nov'), findsOneWidget);
    await choose(t, find.byKey(const Key('plan-tab-2')));
    expect(find.text('Pull, past 3 months'), findsOneWidget);
  });

  testWidgets('an exercise not trained in the range still counts', (t) async {
    await t.runAsync(() async {
      await ago(200, bench.id, 50, 8);
      await ago(25, pull.id, 40, 8);
      await ago(1, pull.id, 40, 8);
    });
    await pump(t);
    expect(find.text('All lifts, past 3 months'), findsOneWidget);
  });

  for (final (days, caption) in [
    (90, 'All lifts, past 3 months'),
    (89, 'All lifts, since 18 Sep'),
  ]) {
    testWidgets('a first session $days days ago reads "$caption"', (t) async {
      await t.runAsync(() => ago(days, bench.id, 50, 8));
      await pump(t);
      expect(find.text(caption), findsOneWidget);
    });
  }

  testWidgets('the caption is one line on a small iPhone', (t) async {
    await t.runAsync(() async {
      await db.renamePlan(plan, 'Push Day');
      await ago(100, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
      await ago(1, pull.id, 40, 8);
    });
    await pump(t, size: const Size(375, 667));
    await choose(t, find.byKey(const Key('plan-tab-1')));
    final caption = find.text('Push Day, past 3 months');
    // One line of 15 px text; two would be about twice as high.
    expect(t.getSize(caption).height, lessThan(30));
  });

  for (final size in phones) {
    for (final text in textScales) {
      testWidgets('a long plan name with "since" fits '
          '${size.width.toInt()}×${size.height.toInt()} at $text', (t) async {
        await t.runAsync(() async {
          await db.renamePlan(plan, longName);
          await ago(25, bench.id, 50, 8);
          await ago(1, pull.id, 40, 8);
        });
        await pump(t, size: size, text: text);
        final tab = find.byKey(const Key('plan-tab-1'));
        await Scrollable.ensureVisible(t.element(tab), alignment: 0.5);
        await t.pumpAndSettle();
        await choose(t, tab);
        final caption = find.text('$longName, since 21 Nov');
        await t.scrollUntilVisible(
          caption,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        expect(t.takeException(), isNull);
        expectInside(t, caption, size);
      });
    }
  }

  testWidgets('one session: baseline only, in every tab', (t) async {
    await t.runAsync(() async {
      await ago(1, bench.id, 102.5, 12);
      await ago(200, pull.id, 40, 8);
    });
    await pump(t);
    expect(heroCount(t), 'No lifts up yet');
    expect(find.text('Building a baseline'), findsOneWidget);
    expect(find.text('1 session each'), findsOneWidget);
    expect(find.text('102.5×12'), findsOneWidget);
    expect(find.byKey(const Key('section-chest')), findsNothing);
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(find.text('Building a baseline'), findsOneWidget);
    expect(find.byKey(Key('progress-row-${bench.id}')), findsOneWidget);
  });

  testWidgets('a lift with two sessions is above the baseline', (t) async {
    await t.runAsync(() async {
      await ago(8, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
      await ago(1, pull.id, 40, 8);
    });
    await pump(t);
    double top(Key k) => t.getTopLeft(find.byKey(k)).dy;
    expect(
      top(const Key('section-chest')),
      lessThan(top(Key('progress-row-${bench.id}'))),
    );
    expect(
      top(Key('progress-row-${bench.id}')),
      lessThan(top(const Key('section-baseline'))),
    );
    expect(
      top(const Key('section-baseline')),
      lessThan(top(Key('progress-row-${pull.id}'))),
    );
  });

  testWidgets('bodyweight reads BW in the hero and the row', (t) async {
    await t.runAsync(() async {
      await ago(8, pullUps.id, 0, 6);
      await ago(1, pullUps.id, 0, 9);
    });
    await pump(t);
    expect(find.text('BW×6 → BW×9'), findsOneWidget);
    expect(find.text('BW×9'), findsOneWidget);
    expect(find.text('+3 reps'), findsOneWidget); // the row
    expect(find.text('+3'), findsOneWidget); // the hero
    expect(find.textContaining('2 sets'), findsOneWidget);
  });

  testWidgets('empty states keep the title and have no hero', (t) async {
    await pump(t);
    expect(find.text('Progress'), findsOneWidget);
    expect(find.byKey(const Key('progress-empty')), findsOneWidget);
    expect(find.text('Your line starts here'), findsOneWidget);
    expect(find.text('All'), findsNothing);
    expect(find.byKey(const Key('lifts-up')), findsNothing);
  });

  testWidgets('nothing in the range: no hero, the tabs stay', (t) async {
    await t.runAsync(() async {
      await ago(200, bench.id, 50, 8);
      await ago(200, pull.id, 40, 8);
    });
    await pump(t);
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byKey(const Key('lifts-up')), findsNothing);
    await choose(t, find.byKey(const Key('plan-tab-2')));
    expect(find.text('Nothing logged in Pull in this range.'), findsOneWidget);
    expect(find.byKey(const Key('plan-tab-0')), findsOneWidget);
  });

  testWidgets('one title on Progress, History keeps its own', (t) async {
    await pump(t, size: const Size(390, 844), home: const Shell());
    await t.tap(find.text('Progress'));
    await settle(t);
    // The page's title and the tab's label.
    expect(find.text('Progress'), findsNWidgets(2));
    await t.tap(find.text('History'));
    await settle(t);
    expect(find.text('History'), findsNWidgets(2));
  });

  for (final size in phones) {
    for (final text in textScales) {
      testWidgets('long names and values fit '
          '${size.width.toInt()}×${size.height.toInt()} at $text', (t) async {
        late int up;
        late int once;
        await t.runAsync(() async {
          up = await db.addCustomExercise(
            name: longName,
            category: ExerciseCategory.push,
            equipment: 'Dumbbell',
            muscles: (primary: [Muscle.upperChest], secondary: []),
          );
          once = await db.addCustomExercise(
            name: 'Single arm cable row with long pause',
            category: ExerciseCategory.pull,
            equipment: 'Cable',
            muscles: (primary: [Muscle.upperChest], secondary: []),
          );
          await ago(8, up, 102.5, 12);
          await ago(1, up, 112.5, 12);
          await ago(8, pullUps.id, 10, 8);
          await ago(1, pullUps.id, 10, 12);
          await ago(1, once, 102.5, 12);
          await ago(200, bench.id, 50, 8);
        });
        await pump(t, size: size, text: text);
        expect(t.takeException(), isNull);
        expectInside(t, find.byKey(const Key('lifts-up')), size);
        final menu = find.byKey(const Key('range-menu'));
        expectTapTarget(t, menu);
        await choose(t, menu);
        for (final r in ['1W', '1M', '3M', '6M', '1Y']) {
          expectInside(t, find.byKey(Key('range-$r')), size);
        }
        await choose(t, find.byKey(const Key('range-3M')));
        expect(t.takeException(), isNull);
        final list = find.byType(Scrollable).first;
        for (final f in [
          find.byKey(Key('progress-row-$up')),
          find.byKey(Key('progress-row-$once')),
          find.byKey(const Key('hidden-note')),
        ]) {
          await t.scrollUntilVisible(f, 100, scrollable: list);
          expect(t.takeException(), isNull);
          expectInside(t, f, size);
        }
        final row = find.byKey(Key('progress-row-$once'));
        await Scrollable.ensureVisible(t.element(row), alignment: 0.5);
        await t.pumpAndSettle();
        await t.tap(row);
        await settle(t);
        expect(find.byKey(const Key('detail-title')), findsOneWidget);
      });
    }
  }
}
