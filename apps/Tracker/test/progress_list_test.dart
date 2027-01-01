// The Progress list: the card of lifts up, the body parts, and its layout.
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

  Future<void> range(WidgetTester t, String r) async {
    await choose(t, find.byKey(const Key('range-menu')));
    await choose(t, find.byKey(Key('range-$r')));
  }

  Finder lifts() =>
      find.byWidgetPredicate((w) => '${w.key}'.contains('hero-lift-'));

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
      ('3M', 'Past 3 months', '3 lifts up'),
      ('1W', 'This week', '1 lift up'),
      ('1M', 'Past month', '2 lifts up'),
      ('6M', 'Past 6 months', '4 lifts up'),
      // The first session ever, 301 days ago, is inside the year.
      ('1Y', 'Since 18 Feb', '5 lifts up'),
    ]) {
      if (range != '3M') {
        await choose(t, find.byKey(const Key('range-menu')));
        await choose(t, find.byKey(Key('range-$range')));
      }
      expect(find.text(caption), findsOneWidget, reason: range);
      expect(heroCount(t), count, reason: range);
    }
    // The card shows three of the five until asked for the rest.
    expect(lifts(), findsNWidgets(3));
    expect(find.text('See all 5'), findsOneWidget);
  });

  testWidgets('See all shows every lift, Show fewer three again', (t) async {
    // Weighted only: bodyweight lifts come after the others.
    final ids = [
      for (final e
          in (await db.catalogue())
              .where((e) => e.equipment != 'Bodyweight')
              .take(12))
        e.id,
    ];
    await t.runAsync(() async {
      for (final (i, id) in ids.indexed) {
        await ago(8, id, 40, 8);
        await ago(1, id, 41.0 + i, 8);
      }
    });
    await pump(t, size: const Size(390, 844));
    expect(lifts(), findsNWidgets(3));
    // The largest gain is first; the smallest waits.
    expect(find.byKey(Key('hero-lift-${ids.last}')), findsOneWidget);
    expect(find.byKey(Key('hero-lift-${ids.first}')), findsNothing);
    final button = find.byKey(const Key('see-all'));
    expectTapTarget(t, button);
    expect(find.text('See all 12'), findsOneWidget);
    await choose(t, button);
    expect(lifts(), findsNWidgets(12));
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    expect(find.text('Show fewer'), findsOneWidget);
    await choose(t, button);
    expect(lifts(), findsNWidgets(3));
    expect(t.takeException(), isNull);
  });

  testWidgets('another range or plan closes the list again', (t) async {
    final ids = [for (final e in (await db.catalogue()).take(5)) e.id];
    await t.runAsync(() async {
      for (final id in ids) {
        await ago(8, id, 40, 8);
        await ago(1, id, 45, 8);
      }
      // A second plan with a session, so there are plan pills.
      await ago(1, pull.id, 40, 8);
    });
    await pump(t);
    await choose(t, find.byKey(const Key('see-all')));
    expect(lifts(), findsNWidgets(5));
    await range(t, '1M');
    expect(lifts(), findsNWidgets(3));
    await choose(t, find.byKey(const Key('see-all')));
    expect(lifts(), findsNWidgets(5));
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(lifts(), findsNWidgets(3));
  });

  /// How far down the page is scrolled.
  double offset(WidgetTester t) => t
      .state<ScrollableState>(
        find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      )
      .position
      .pixels;

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('the open list fits, and closing it goes back to the top '
          '${size.width.toInt()}×${size.height.toInt()} at $text', (t) async {
        await t.runAsync(() async {
          for (var i = 0; i < 8; i++) {
            final id = await db.addCustomExercise(
              name: '$longName $i',
              category: ExerciseCategory.push,
              equipment: 'Dumbbell',
              muscles: (primary: [Muscle.upperChest], secondary: []),
            );
            await ago(8, id, 102.5, 12);
            await ago(1, id, 112.5 + i, 12);
          }
          // A second plan with a session, so there are plan pills.
          await ago(1, pull.id, 40, 8);
        });
        await pump(t, size: size, text: text);
        final button = find.byKey(const Key('see-all'));
        final list = find.byType(Scrollable).first;
        Future<void> openAndGoDown() async {
          await t.scrollUntilVisible(button, 100, scrollable: list);
          await Scrollable.ensureVisible(t.element(button), alignment: 0.5);
          await t.pumpAndSettle();
          expectTapTarget(t, button);
          await choose(t, button);
          await t.scrollUntilVisible(button, 200, scrollable: list);
          await Scrollable.ensureVisible(t.element(button), alignment: 0.5);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          expect(offset(t), greaterThan(0));
        }

        // Show fewer.
        await openAndGoDown();
        await choose(t, button);
        expect(offset(t), 0);
        // A swipe to another plan.
        await openAndGoDown();
        await t.fling(button, const Offset(-250, 0), 1500);
        await t.pumpAndSettle();
        expect(offset(t), 0);
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('three lifts up need no button', (t) async {
    final ids = [for (final e in (await db.catalogue()).take(3)) e.id];
    await t.runAsync(() async {
      for (final id in ids) {
        await ago(8, id, 40, 8);
        await ago(1, id, 45, 8);
      }
    });
    await pump(t);
    expect(find.byKey(const Key('see-all')), findsNothing);
    expect(lifts(), findsNWidgets(3));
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
    expect(find.text('Since 7 Dec'), findsOneWidget);
    expect(heroCount(t), 'No lifts up yet');
    expect(find.byKey(Key('hero-lift-${bench.id}')), findsNothing);
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(find.text('Since 8 Dec'), findsOneWidget);
    expect(heroCount(t), '1 lift up');
  });

  testWidgets('a history shorter than the range says since when', (t) async {
    await t.runAsync(() async {
      await ago(25, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
    });
    await pump(t);
    expect(find.text('Since 21 Nov'), findsOneWidget);
    for (final r in ['1M', '6M', '1Y']) {
      await range(t, r);
      expect(find.text('Since 21 Nov'), findsOneWidget, reason: r);
    }
    await range(t, '1W');
    expect(find.text('This week'), findsOneWidget);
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
    expect(find.text('Past 3 months'), findsOneWidget);
    await range(t, '1M');
    expect(find.text('Past month'), findsOneWidget);
    await range(t, '6M');
    expect(find.text('Since 7 Sep'), findsOneWidget);
  });

  testWidgets('"since" looks only at the exercises of the tab', (t) async {
    await t.runAsync(() async {
      await ago(200, pull.id, 40, 8);
      await ago(1, pull.id, 40, 8);
      await ago(25, bench.id, 50, 8);
    });
    await pump(t);
    expect(find.text('Past 3 months'), findsOneWidget);
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(find.text('Since 21 Nov'), findsOneWidget);
    await choose(t, find.byKey(const Key('plan-tab-2')));
    expect(find.text('Past 3 months'), findsOneWidget);
  });

  testWidgets('an exercise not trained in the range still counts', (t) async {
    await t.runAsync(() async {
      await ago(200, bench.id, 50, 8);
      await ago(25, pull.id, 40, 8);
      await ago(1, pull.id, 40, 8);
    });
    await pump(t);
    expect(find.text('Past 3 months'), findsOneWidget);
  });

  for (final (days, caption) in [
    (90, 'Past 3 months'),
    (89, 'Since 18 Sep'),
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
    final caption = find.text('Past 3 months');
    // One line of 15 px text; two would be about twice as high.
    expect(t.getSize(caption).height, lessThan(30));
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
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
        final caption = find.text('Since 21 Nov');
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

  testWidgets('one session: listed in its body part, with no change', (t) async {
    await t.runAsync(() async {
      await ago(1, bench.id, 102.5, 12);
      await ago(200, pull.id, 40, 8);
    });
    await pump(t);
    expect(heroCount(t), 'No lifts up yet');
    expect(find.text('Building a baseline'), findsNothing);
    expect(find.byKey(const Key('section-chest')), findsOneWidget);
    final row = find.byKey(Key('progress-row-${bench.id}'));
    Finder inRow(String s) =>
        find.descendant(of: row, matching: find.textContaining(s));
    expect(inRow('102.5×12'), findsOneWidget);
    expect(inRow('1RM 143.5 kg'), findsOneWidget);
    // Name, estimated 1RM and best set; no change line.
    expect(
      find.descendant(of: row, matching: find.byType(Text)),
      findsNWidgets(3),
    );
    await choose(t, find.byKey(const Key('plan-tab-1')));
    expect(row, findsOneWidget);
  });

  testWidgets('a change is grey, up or down, and the muscle is left out', (
    t,
  ) async {
    await t.runAsync(() async {
      await ago(8, bench.id, 50, 8);
      await ago(1, bench.id, 55, 8);
      await ago(8, pull.id, 40, 8);
      await ago(1, pull.id, 35, 8);
    });
    await pump(t);
    for (final change in ['+5 kg', '−5 kg']) {
      final in_ = find.descendant(
        of: find.byWidgetPredicate((w) => '${w.key}'.contains('progress-row-')),
        matching: find.text(change),
      );
      expect(t.widget<Text>(in_).style!.color, Tokens.muted, reason: change);
    }
    expect(find.textContaining('${bench.muscle} ·'), findsNothing);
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
    expect(find.text('2 sets'), findsOneWidget);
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
    for (final text in textScalesOn(size)) {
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
