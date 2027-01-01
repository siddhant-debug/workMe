import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/today_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late int exercise;

  // Friday 18 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 18, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    exercise = (await db.catalogue()).first.id;
  });
  tearDown(() => db.close());

  Future<void> sessions(List<DateTime> at) async {
    final plan = await db.createPlan('Push', [exercise]);
    for (final d in at) {
      final w = await db.startWorkout(plan, d);
      await db.logSet(w, exercise, 40, 10, d);
    }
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
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  final row = find.byKey(const Key('week-row'));

  /// The days with a tick among those on the screen, as day of the month.
  List<int> ticked(WidgetTester t) {
    final screen = Offset.zero & t.view.physicalSize;
    return [
      for (var d = 1; d <= 31; d++)
        for (final e in find.byKey(Key('day-done-12-$d')).evaluate())
          if (screen.contains(t.getCenter(find.byWidget(e.widget)))) d,
    ];
  }

  Future<void> swipe(WidgetTester t, double dx) async {
    await t.drag(row, Offset(dx, 0));
    await t.pumpAndSettle();
  }

  testWidgets('only this week\'s days are ticked, and a swipe changes nothing', (
    t,
  ) async {
    await t.runAsync(
      () => sessions([
        DateTime(2026, 12, 1, 9), // Tuesday, two weeks back
        DateTime(2026, 12, 7, 9), // last Monday
        DateTime(2026, 12, 9, 9),
        DateTime(2026, 12, 15, 9), // this week
      ]),
    );
    await pump(t);
    expect(ticked(t), [15]);
    await swipe(t, 250);
    expect(ticked(t), [15]);
    expect(find.text('7 – 13 Dec'), findsNothing);
  });

  testWidgets('with nothing before this week the row does not move', (t) async {
    await t.runAsync(() => sessions([DateTime(2026, 12, 15, 9)]));
    await pump(t);
    final monday = find.text('M').first;
    final before = t.getTopLeft(monday);
    await swipe(t, 250);
    expect(t.getTopLeft(monday), before);
    expect(ticked(t), [15]);
  });

  testWidgets('the row keeps the page margin', (t) async {
    await t.runAsync(() => sessions([DateTime(2026, 12, 7, 9)]));
    await pump(t);
    expect(t.getRect(row).left, Tokens.side);
    expect(t.getRect(row).right, 390 - Tokens.side);
  });

  for (final size in phones) {
    for (final text in [...textScalesOn(size), if (size == phones.first) 3.1]) {
      testWidgets('the week row fits ${size.width.toInt()} at text $text', (
        t,
      ) async {
        await t.runAsync(() => sessions([DateTime(2026, 11, 30, 9)]));
        await pump(t, size: size, text: text);
        await t.ensureVisible(row);
        await t.pumpAndSettle();
        for (final letter in ['M', 'T', 'W', 'F', 'S']) {
          final days = find.descendant(of: row, matching: find.text(letter));
          expect(days, findsWidgets);
          expectInside(t, days, size);
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
