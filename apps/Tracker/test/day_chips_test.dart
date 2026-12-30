// The sliding row of chips paints to the screen's edges and starts at the
// page margin, on every screen that has one.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/day_picker.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final bench = (await db.catalogue()).first.id;
    // Long names, so the row is wider than the screen.
    for (final name in ['Upper body strength', 'Lower body and core']) {
      final plan = await db.createPlan(name, [bench]);
      final at = DateTime(2026, 12, 14, 9);
      final w = await db.startWorkout(plan, at);
      await db.logSet(w, bench, 40, 10, at);
      await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    }
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester t, Widget home) async {
    // The smallest iPhone.
    t.view.physicalSize = phones.first;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  /// The part of the screen that [leaf] can paint on, after every clip above.
  Rect paintClip(RenderObject leaf) {
    var clip = Rect.largest;
    var child = leaf;
    while (child.parent != null) {
      final parent = child.parent!;
      final own = parent.describeApproximatePaintClip(child);
      if (own != null) {
        clip = clip.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), own),
        );
      }
      child = parent;
    }
    return clip;
  }

  Future<void> check(WidgetTester t) async {
    final picker = find.byType(DayPicker);
    await t.ensureVisible(picker);
    await t.pumpAndSettle();
    final row = find.descendant(of: picker, matching: find.byType(Row)).first;
    // It has to slide, or there is nothing to clip.
    expect(t.getSize(row).width, greaterThan(phones.first.width));
    final clip = paintClip(t.renderObject(row));
    expect(clip.left, 0, reason: 'chips run to the left edge');
    expect(clip.right, phones.first.width, reason: 'and to the right edge');
  }

  /// Unscrolled, the first chip starts at the page margin.
  void atMargin(WidgetTester t, String firstKey) {
    expect(t.getRect(find.byKey(Key(firstKey))).left, Tokens.side);
  }

  for (final text in textScales) {
    testWidgets('a tapped chip is brought inside the margins, at $text', (
      t,
    ) async {
      var selected = 0;
      const names = ['All', longName, 'Lower body and core', 'Arms'];
      await pumpOn(
        t,
        // The full width: the picker keeps the page margin itself.
        StatefulBuilder(
          builder: (context, setState) => DayPicker(
            names,
            selected: selected,
            onSelect: (i) => setState(() => selected = i),
          ),
        ),
        size: phones.first,
        text: text,
      );
      final right = phones.first.width - Tokens.side;
      // The chip itself: the keyed box also holds the gap before it.
      Finder chip(int i) => find.descendant(
        of: find.byKey(Key('split-day-$i${i == selected ? '-current' : ''}')),
        matching: find.byType(InkWell),
      );
      Future<void> pick(int i) async {
        await t.ensureVisible(chip(i));
        await t.pumpAndSettle();
        await t.tap(chip(i));
        await t.pumpAndSettle();
        expect(selected, i);
      }

      await pick(3);
      expect(t.getRect(chip(3)).right, lessThanOrEqualTo(right + 0.5));
      // Slid to the end, the last chip stops at the page margin.
      expect(t.getRect(chip(3)).right, closeTo(right, 0.5));
      await pick(2);
      expect(t.getRect(chip(2)).left, greaterThanOrEqualTo(Tokens.side - 0.5));
      expect(t.getRect(chip(2)).right, lessThanOrEqualTo(right + 0.5));
      await pick(0);
      expect(t.getRect(chip(0)).left, closeTo(Tokens.side, 0.5));
      expect(t.takeException(), isNull);
    });
  }

  ScrollPosition row(WidgetTester t) => t
      .state<ScrollableState>(
        find.descendant(
          of: find.byType(DayPicker),
          matching: find.byType(Scrollable),
        ),
      )
      .position;

  group('a lead chip', () {
    const names = [
      'Upper body strength',
      'Lower body and core',
      'Arms and shoulders',
      'Back and biceps',
      'Legs and glutes',
    ];
    late int lead;
    late int selected;
    late StateSetter change;

    Future<void> open(WidgetTester t, int at, {double text = 1}) async {
      lead = selected = at;
      await pumpOn(
        t,
        StatefulBuilder(
          builder: (context, setState) {
            change = setState;
            return DayPicker(
              names,
              lead: lead,
              selected: selected,
              onSelect: (i) => setState(() => selected = i),
            );
          },
        ),
        size: phones.first,
        text: text,
      );
      await t.pumpAndSettle();
    }

    Finder chip(int i) => find.descendant(
      of: find.byKey(Key('split-day-$i${i == selected ? '-current' : ''}')),
      matching: find.byType(InkWell),
    );

    for (final text in textScales) {
      testWidgets('is at the left margin on open, at $text', (t) async {
        await open(t, 2, text: text);
        expect(t.getRect(chip(2)).left, closeTo(Tokens.side, 0.5));
      });
    }

    for (final text in textScales) {
      testWidgets('leaves the chip before it off the screen, at $text', (
        t,
      ) async {
        await open(t, 2, text: text);
        expect(t.getRect(chip(1)).right, lessThanOrEqualTo(0.5));
      });
    }

    testWidgets('that is last still reaches the left margin', (t) async {
      await open(t, 4);
      expect(t.getRect(chip(4)).left, closeTo(Tokens.side, 0.5));
      expect(t.getRect(chip(3)).right, lessThanOrEqualTo(0.5));
    });

    testWidgets('tapping another chip does not jump the row', (t) async {
      await open(t, 2);
      // Slides the row so the next chip starts in the middle of the screen.
      row(t).jumpTo(row(t).pixels + t.getRect(chip(3)).left - 160);
      await t.pumpAndSettle();
      await t.tapAt(t.getRect(chip(3)).centerLeft + const Offset(10, 0));
      await t.pumpAndSettle();
      expect(selected, 3);
      // Only as far as it takes to show the chip, not back to the lead.
      expect((t.getRect(chip(2)).left - Tokens.side).abs(), greaterThan(1));
      expect(t.getRect(chip(3)).left, greaterThanOrEqualTo(Tokens.side - 0.5));
    });

    testWidgets('the row follows when the lead changes', (t) async {
      await open(t, 1);
      change(() => lead = selected = 2);
      await t.pumpAndSettle();
      expect(t.getRect(chip(2)).left, closeTo(Tokens.side, 0.5));
    });
  });

  /// Slides the row so chip [i] lies under [x], then taps there.
  Future<void> tapAtX(WidgetTester t, String prefix, int i, double x) async {
    await t.ensureVisible(find.byType(DayPicker));
    await t.pumpAndSettle();
    final chip = find.descendant(
      of: find.byKey(Key('$prefix-$i')),
      matching: find.byType(InkWell),
    );
    final position = row(t);
    position.jumpTo(
      (position.pixels + t.getRect(chip).left - (x - 6)).clamp(
        0,
        position.maxScrollExtent,
      ),
    );
    await t.pumpAndSettle();
    final rect = t.getRect(chip);
    expect(rect.left, lessThanOrEqualTo(x));
    expect(rect.right, greaterThan(x));
    await t.tapAt(Offset(x, rect.center.dy));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
    expect(find.byKey(Key('$prefix-$i-current')), findsOneWidget);
  }

  Future<void> saveSplit(WidgetTester t) => t.runAsync(() async {
    final ids = [for (final p in await db.select(db.dayPlans).get()) p.id];
    await db.saveSplit(name: 'UL', days: [ids[0], null, ids[1]]);
  });

  // Both of these are inside the 22 px margins.
  final margins = {'left': 8.0, 'right': phones.first.width - 10};

  for (final MapEntry(key: side, value: x) in margins.entries) {
    // A chip far enough along the row to be slid under [x].
    final i = side == 'left' ? 1 : 2;

    testWidgets('a tap in the $side margin picks the chip, Today', (t) async {
      await saveSplit(t);
      await pump(t, Scaffold(body: TodayView(onStart: () {})));
      // Day 0 is current at first and day 1 is the rest day, so pick day 2.
      // For the left margin, then go back to day 0.
      if (side == 'right') {
        await tapAtX(t, 'split-day', 2, x);
      } else {
        await tapAtX(t, 'split-day', 2, phones.first.width / 2);
        await tapAtX(t, 'split-day', 0, x);
      }
    });

    for (final (name, home) in [
      ('Progress', const Scaffold(body: ProgressView())),
      ('History', const Scaffold(body: HistoryView())),
    ]) {
      testWidgets('a tap in the $side margin picks the chip, $name', (t) async {
        await pump(t, home);
        await tapAtX(t, 'plan-tab', i, x);
      });
    }

    testWidgets('a tap in the $side margin picks the chip, plan builder', (
      t,
    ) async {
      await pump(t, const PlanBuilderScreen());
      // A part far enough along the row to be slid under x.
      await tapAtX(t, 'part', side == 'left' ? 1 : 4, x);
    });
  }

  for (final (name, home) in [
    ('Progress', const Scaffold(body: ProgressView())),
    ('History', const Scaffold(body: HistoryView())),
  ]) {
    testWidgets('a drag from a margin slides the chips, not the tabs, $name', (
      t,
    ) async {
      await pump(t, home);
      // The middle tab, so a swipe could go either way.
      await tapAtX(t, 'plan-tab', 1, phones.first.width / 2);
      final current = find.byKey(const Key('plan-tab-1-current'));
      final y = t.getCenter(current).dy;
      for (final MapEntry(key: side, value: x) in margins.entries) {
        for (final dx in [-150.0, 150.0]) {
          final position = row(t);
          position.jumpTo(position.maxScrollExtent / 2);
          await t.pumpAndSettle();
          final before = position.pixels;
          await t.flingFrom(Offset(x, y), Offset(dx, 0), 1000);
          await t.pumpAndSettle();
          final why = 'from the $side margin by $dx';
          expect(current, findsOneWidget, reason: why);
          expect(
            position.pixels,
            dx < 0 ? greaterThan(before) : lessThan(before),
            reason: why,
          );
        }
      }
      // The same swipe below the chips does change the tab.
      await t.flingFrom(Offset(160, y + 300), const Offset(-150, 0), 1000);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('plan-tab-2-current')), findsOneWidget);
    });
  }

  testWidgets('Today', (t) async {
    await saveSplit(t);
    await pump(t, Scaffold(body: TodayView(onStart: () {})));
    // What is around the chips keeps the page margin.
    atMargin(t, 'today-title');
    final start = t.getRect(find.byKey(const Key('start-workout')));
    expect(start.left, Tokens.side);
    expect(start.right, phones.first.width - Tokens.side);
    await check(t);
  });

  testWidgets('Progress', (t) async {
    await pump(t, const Scaffold(body: ProgressView()));
    expect(t.getRect(find.text('Progress')).left, Tokens.side);
    atMargin(t, 'plan-tab-0-current');
    atMargin(t, 'lifts-up');
    await check(t);
  });

  testWidgets('History', (t) async {
    await pump(t, const Scaffold(body: HistoryView()));
    expect(t.getRect(find.text('History')).left, Tokens.side);
    atMargin(t, 'plan-tab-0-current');
    await check(t);
  });

  testWidgets('plan builder', (t) async {
    await pump(t, const PlanBuilderScreen());
    await check(t);
    atMargin(t, 'part-0-current');
  });
}
