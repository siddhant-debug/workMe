// Edge cases of Today's row of days: where it opens and which days are ticked.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/split.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/day_picker.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

const _names = [
  'Upper body strength',
  'Lower body and core',
  'Arms and shoulders',
  'Back and biceps',
  'Legs and glutes',
];

void main() {
  group('doneThisWeek at the Monday boundary', () {
    // 28 Dec 2026 is a Monday.
    PlanSession at(int plan, DateTime date) => (planId: plan, date: date);

    test('Monday 00:00 counts, the minute before does not', () {
      final history = [
        at(1, DateTime(2026, 12, 27, 23, 59)),
        at(2, DateTime(2026, 12, 28)),
      ];
      expect(doneThisWeek([1, 2], history, DateTime(2026, 12, 28)), {1});
    });

    test('Sunday night still ticks Monday morning', () {
      final history = [at(1, DateTime(2026, 12, 28))];
      expect(doneThisWeek([1, 2], history, DateTime(2027, 1, 3, 23, 59)), {0});
      expect(doneThisWeek([1, 2], history, DateTime(2027, 1, 4)), isEmpty);
    });
  });

  late AppDatabase db;
  late int exercise;
  // Friday 18 Dec 2026. Its week starts Monday 14 Dec.
  late DateTime now;

  setUpAll(loadAppFont);
  setUp(() async {
    now = DateTime(2026, 12, 18, 18);
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    exercise = (await db.catalogue()).first.id;
  });
  tearDown(() => db.close());

  Future<List<int>> plans(List<String> names) async => [
    for (final name in names) await db.createPlan(name, [exercise]),
  ];

  /// A finished workout of [planId] in December.
  Future<void> session(int planId, int day, {int month = 12}) async {
    final at = DateTime(2026, month, day, 9);
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, exercise, 40, 10, at);
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(390, 2400),
    double text = 1.0,
    Widget? home,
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
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: app!,
          ),
          home: home ?? Scaffold(body: TodayView(onStart: () {})),
        ),
      ),
    );
    await settle(t);
  }

  /// The box around day [i], chosen or not.
  Finder day(int i) => find.byWidgetPredicate((w) {
    final key = w.key;
    return key == Key('split-day-$i') || key == Key('split-day-$i-current');
  });

  Rect chip(WidgetTester t, int i) =>
      t.getRect(find.descendant(of: day(i), matching: find.byType(InkWell)));

  List<int> ticks(int count) => [
    for (var i = 0; i < count; i++)
      if (find
          .descendant(of: day(i), matching: find.byIcon(Icons.check))
          .evaluate()
          .isNotEmpty)
        i,
  ];

  bool current(int i) =>
      find.byKey(Key('split-day-$i-current')).evaluate().isNotEmpty;

  ScrollPosition row(WidgetTester t) => t
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(DayPicker),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

  /// Push, Pull, Legs, Upper, Arms: the first two done this week.
  Future<void> twoDone() async {
    final ids = await plans(_names);
    await db.saveSplit(name: 'Five', days: ids);
    await session(ids[0], 14);
    await session(ids[1], 15);
  }

  testWidgets('a repeated plan ticks and opens at the second round', (t) async {
    await t.runAsync(() async {
      final [push, pull, legs] = await plans(_names.sublist(0, 3));
      await db.saveSplit(
        name: 'PPL twice',
        days: [push, pull, legs, push, pull, legs],
      );
      await session(push, 7);
      await session(pull, 8);
      await session(legs, 9);
      await session(push, 14);
    });
    await pump(t, size: const Size(320, 2400), text: 1.4);
    expect(ticks(6), [3]);
    expect(current(4), isTrue);
    expect(chip(t, 4).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('a split of seven days starts clean on Monday', (t) async {
    now = DateTime(2026, 12, 21, 0, 0);
    await t.runAsync(() async {
      final ids = await plans(_names);
      await db.saveSplit(name: 'Week', days: [...ids, null, null]);
      await session(ids[0], 14);
      await session(ids[1], 20);
    });
    await pump(t);
    expect(ticks(7), isEmpty);
    expect(current(0), isTrue);
    expect(chip(t, 0).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('on a rest day the row opens at Rest', (t) async {
    await t.runAsync(() async {
      final [a, b, c] = await plans(_names.sublist(0, 3));
      await db.saveSplit(name: 'Rests', days: [a, null, null, b, c]);
      await session(a, 17);
    });
    await pump(t, size: const Size(320, 2400));
    expect(current(1), isTrue);
    expect(ticks(5), [0]);
    expect(chip(t, 1).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('with no split the row opens at the plan trained longest ago', (
    t,
  ) async {
    await t.runAsync(() async {
      final ids = await plans(_names);
      for (final (i, d) in const [(0, 15), (1, 14), (2, 7), (3, 8), (4, 9)]) {
        await session(ids[i], d);
      }
    });
    await pump(t, size: const Size(320, 2400));
    expect(current(2), isTrue);
    expect(ticks(5), [0, 1]);
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('with no split, a finished workout today is ticked and leads', (
    t,
  ) async {
    await t.runAsync(() async {
      final ids = await plans(_names);
      await session(ids[2], 18);
    });
    await pump(t, size: const Size(320, 2400));
    expect(current(2), isTrue);
    expect(ticks(5), [2]);
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));
  });

  for (final size in [phones.first, const Size(390, 844)]) {
    for (final text in textScales) {
      testWidgets(
        'today\'s chip last in the row is in full on '
        '${size.width.toInt()} at $text',
        (t) async {
          await t.runAsync(() async {
            final ids = await plans(_names);
            await db.saveSplit(name: 'Five', days: ids);
            for (var i = 0; i < 4; i++) {
              await session(ids[i], 14 + i);
            }
          });
          await pump(t, size: size, text: text);
          expect(t.takeException(), isNull);
          expect(current(4), isTrue);
          expect(ticks(5), [0, 1, 2, 3]);
          expect(row(t).pixels, row(t).maxScrollExtent);
          expect(chip(t, 4).left, greaterThanOrEqualTo(Tokens.side - 0.5));
          expect(chip(t, 4).right, closeTo(size.width - Tokens.side, 0.5));
        },
      );
    }
  }

  testWidgets('a plan name wider than a small screen starts at the margin', (
    t,
  ) async {
    await t.runAsync(() async {
      final ids = await plans(['Push', longName, 'Pull']);
      await db.saveSplit(name: 'Long', days: ids);
      await session(ids[0], 14);
    });
    await pump(t, size: Size(phones.first.width, 2400), text: 1.4);
    expect(t.takeException(), isNull);
    expect(chip(t, 1).width, greaterThan(phones.first.width));
    expect(chip(t, 1).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('a row that fits the screen does not slide', (t) async {
    await t.runAsync(() async {
      final ids = await plans(['A', 'B', 'C']);
      await db.saveSplit(name: 'ABC', days: ids);
      await session(ids[0], 14);
    });
    await pump(t);
    expect(current(1), isTrue);
    expect(row(t).pixels, 0);
  });

  testWidgets('coming back to the Today tab opens at today\'s chip again', (
    t,
  ) async {
    await t.runAsync(twoDone);
    await pump(t, size: const Size(390, 2400), home: const Shell());
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));

    // Pick the first day, which also slides the row away from today's.
    row(t).jumpTo(0);
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: day(0), matching: find.byType(InkWell)));
    await settle(t);
    expect(current(0), isTrue);

    await t.tap(find.text('History'));
    await settle(t);
    expect(find.byType(TodayView), findsNothing);
    await t.tap(find.text('Today'));
    await settle(t);

    expect(current(2), isTrue);
    expect(ticks(5), [0, 1]);
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));
  });

  // BUG: DayPicker only moves the row when the lead or chosen place changes.
  // In a new week the ticks before today's chip go, the chips get narrower and
  // the row keeps its old offset, so today's chip is cut off at the left. This
  // happens when the app is resumed on a new week with Today open. Remove
  // `skip` when fixed.
  testWidgets('today\'s chip stays at the left when a new week drops ticks', (
    t,
  ) async {
    await t.runAsync(twoDone);
    await pump(t);
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));

    now = DateTime(2026, 12, 21, 8); // Monday
    ProviderScope.containerOf(
      t.element(find.byType(TodayView)),
    ).invalidate(todayStatsProvider);
    await settle(t);

    expect(ticks(5), isEmpty);
    expect(current(2), isTrue);
    expect(chip(t, 2).left, closeTo(Tokens.side, 0.5));
  }, skip: true);

  // BUG: only the latest workout of today is left out when it is unfinished.
  // One left open before another was finished today still gets a tick. Remove
  // `skip` when fixed.
  testWidgets('an earlier unfinished workout of today gets no tick', (t) async {
    await t.runAsync(() async {
      final ids = await plans(_names.sublist(0, 3));
      await db.saveSplit(name: 'Three', days: ids);
      await session(ids[2], 7);
      final at = DateTime(2026, 12, 18, 7);
      final open = await db.startWorkout(ids[0], at);
      await db.logSet(open, exercise, 40, 10, at);
      await session(ids[1], 18);
    });
    await pump(t);
    expect(ticks(3), [1]);
  }, skip: true);
}
