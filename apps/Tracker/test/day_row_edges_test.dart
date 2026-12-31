// Edge cases of which plan Today offers, and of the row of chips.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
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
          home: Scaffold(body: TodayView(onStart: () {})),
        ),
      ),
    );
    await settle(t);
  }

  String title(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('today-title'))).data!;

  testWidgets('a repeated plan goes on at the second round', (t) async {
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
    expect(t.takeException(), isNull);
    expect(title(t), _names[1]);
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
    expect(find.byIcon(Icons.check), findsNothing);
    expect(title(t), _names[0]);
  });

  testWidgets('on a rest day of the split Today says Rest day', (t) async {
    await t.runAsync(() async {
      final [a, b, c] = await plans(_names.sublist(0, 3));
      await db.saveSplit(name: 'Rests', days: [a, null, null, b, c]);
      await session(a, 17);
    });
    await pump(t, size: const Size(320, 2400));
    expect(title(t), 'Rest day');
    expect(
      find.text('${_names[1]} is in 2 days, with 1 exercise.'),
      findsOneWidget,
    );
  });

  testWidgets('with no split Today offers the plan trained longest ago', (
    t,
  ) async {
    await t.runAsync(() async {
      final ids = await plans(_names);
      for (final (i, d) in const [(0, 15), (1, 14), (2, 7), (3, 8), (4, 9)]) {
        await session(ids[i], d);
      }
    });
    await pump(t, size: const Size(320, 2400));
    expect(title(t), _names[2]);
  });

  testWidgets('with no split, a finished workout today is shown', (t) async {
    await t.runAsync(() async {
      final ids = await plans(_names);
      await session(ids[2], 18);
    });
    await pump(t, size: const Size(320, 2400));
    expect(title(t), _names[2]);
    expect(find.text('Done today'), findsOneWidget);
    expect(find.byKey(const Key('day-done-12-18')), findsOneWidget);
  });

  testWidgets('a plan name wider than a small screen starts at the margin', (
    t,
  ) async {
    await pumpOn(
      t,
      DayPicker(
        const ['Push', longName, 'Pull'],
        selected: 1,
        onSelect: (_) {},
      ),
      size: phones.first,
      text: 1.4,
    );
    expect(t.takeException(), isNull);
    final chip = find.descendant(
      of: find.byKey(const Key('split-day-1-current')),
      matching: find.byType(InkWell),
    );
    expect(t.getRect(chip).width, greaterThan(phones.first.width));
    expect(t.getRect(chip).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('a row that fits the screen does not slide', (t) async {
    await pumpOn(
      t,
      DayPicker(const ['A', 'B', 'C'], selected: 1, onSelect: (_) {}),
    );
    final row = t.state<ScrollableState>(find.byType(Scrollable));
    expect(row.position.pixels, 0);
  });

  // A row the lazy list let go of is built again with the pick it had.
  testWidgets('a row built with a later chip picked shows it', (t) async {
    await pumpOn(
      t,
      DayPicker(_names, selected: 4, onSelect: (_) {}),
      size: phones.first,
    );
    final chip = find.descendant(
      of: find.byKey(const Key('split-day-4-current')),
      matching: find.byType(InkWell),
    );
    expect(t.getRect(chip).left, greaterThanOrEqualTo(Tokens.side - 0.5));
    expect(t.getRect(chip).right, closeTo(phones.first.width - Tokens.side, 0.5));
  });

  testWidgets('a new week drops the ticks and keeps the split\'s place', (
    t,
  ) async {
    await t.runAsync(() async {
      final ids = await plans(_names);
      await db.saveSplit(name: 'Five', days: ids);
      await session(ids[0], 14);
      await session(ids[1], 15);
    });
    await pump(t);
    expect(title(t), _names[2]);
    expect(find.byIcon(Icons.check), findsNWidgets(2));

    now = DateTime(2026, 12, 21, 8); // Monday
    ProviderScope.containerOf(
      t.element(find.byType(TodayView)),
    ).invalidate(todayStatsProvider);
    await settle(t);

    expect(find.byIcon(Icons.check), findsNothing);
    expect(title(t), _names[2]);
  });
}
