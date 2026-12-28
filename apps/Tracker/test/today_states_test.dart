import 'dart:async';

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

  Future<int> plan(String name) => db.createPlan(name, [exercise]);

  Future<void> session(int planId, DateTime at) async {
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, exercise, 40, 10, at);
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

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  for (final (sessions, headline) in [
    (4, '4 of 5'),
    (5, '5 for 5'),
    (6, '6 this week'),
  ]) {
    testWidgets('$sessions sessions this week reads "$headline"', (t) async {
      await t.runAsync(() async {
        final push = await plan('Push');
        for (var i = 0; i < sessions; i++) {
          await session(push, DateTime(2026, 12, 14 + i % 5, 8 + i));
        }
      });
      await pump(t);
      expect(textOf(t, 'week-headline'), headline);
    });
  }

  testWidgets('without a split there is no day number or split line', (t) async {
    await t.runAsync(() => plan('Push'));
    await pump(t);
    expect(find.textContaining('Day '), findsNothing);
    expect(find.byKey(const Key('split-day-0-current')), findsNothing);
    expect(find.text('1 exercise'), findsOneWidget);
    // The one exercise was never done.
    expect(find.text('brand\nnew'), findsOneWidget);
    expect(find.text('to\nbeat'), findsNothing);
    expect(find.text('to\nmatch'), findsNothing);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('set a baseline'), findsOneWidget);
    expect(find.text('No previous session'), findsOneWidget);
  });

  testWidgets('a nine day split shows the day and every name', (t) async {
    await t.runAsync(() async {
      final ids = [for (var i = 0; i < 7; i++) await plan('Plan $i')];
      await db.saveSplit(
        name: 'Nine',
        days: [...ids.take(4), null, ...ids.skip(4), null],
      );
    });
    await pump(t);
    expect(find.text('Day 1 of 9'), findsOneWidget);
    expect(find.byKey(const Key('split-day-0-current')), findsOneWidget);
    expect(find.byKey(const Key('split-day-8')), findsOneWidget);
  });

  testWidgets('a rest day says when the next plan is', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      await session(upper, DateTime(2026, 12, 17, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest');
    expect(textOf(t, 'week-headline'), 'Nothing to beat today');
    expect(find.text('Day 2 of 4'), findsOneWidget);
    expect(find.text('1 of 5 this week'), findsOneWidget);
    expect(find.text('Next: Lower'), findsOneWidget);
    expect(find.text('Day 4 of 4'), findsOneWidget);
    expect(find.text('In 2 days'), findsOneWidget);
    expect(find.byKey(const Key('rest-marker')), findsOneWidget);
  });

  testWidgets('trained today, rest comes next', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, lower]);
      await session(upper, DateTime(2026, 12, 18, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest comes next');
    expect(find.text('Day 3 of 3'), findsOneWidget);
    expect(find.textContaining('In '), findsNothing);
    expect(find.byKey(const Key('rest-marker')), findsNothing);
    expect(find.byKey(const Key('continue-workout')), findsOneWidget);
  });

  testWidgets('first open shows how it works', (t) async {
    await pump(t);
    expect(find.text('Welcome to PlusOne'), findsOneWidget);
    expect(find.text('Beat last time.'), findsOneWidget);
    expect(find.text('How it works'), findsOneWidget);
    expect(find.text('Beat it'), findsOneWidget);
    expect(find.byKey(const Key('settings-button')), findsOneWidget);
    expect(find.byKey(const Key('backup-note')), findsNothing);
    expect(find.byKey(const Key('continue-workout')), findsNothing);
  });

  testWidgets('first open keeps the backup note when sessions exist', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      await session(push, DateTime(2026, 12, 17, 9));
      await db.customStatement('DELETE FROM day_plan_exercises');
      await db.customStatement('DELETE FROM day_plans');
    });
    await pump(t);
    expect(find.text('No plans yet'), findsOneWidget);
    expect(find.byKey(const Key('backup-note')), findsOneWidget);
  });

  testWidgets('shows a spinner while loading and the error after', (t) async {
    final stats = Completer<TodayStats>();
    await t.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [todayStatsProvider.overrideWith((ref) => stats.future)],
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: TodayView(onStart: () {})),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    stats.completeError('boom');
    await t.pump();
    await t.pump();
    expect(find.text('Could not load: boom'), findsOneWidget);
  });

  /// Every state that has its own layout, with long names and old sessions.
  final states = <String, Future<void> Function()>{
    'a training day': () async {
      final long = await plan(longName);
      final other = await plan('Lower body and core work');
      await db.saveSplit(
        name: longName,
        days: [other, long, null, other, long, null, other, long, null],
      );
      await session(other, DateTime(2026, 12, 17, 9));
      await session(long, DateTime(2026, 12, 18, 9));
    },
    'a rest day': () async {
      final long = await plan(longName);
      final other = await plan('Lower');
      await db.saveSplit(name: longName, days: [other, null, null, long]);
      await session(other, DateTime(2026, 12, 18, 9));
    },
    'first open': () async {
      final long = await plan(longName);
      await session(long, DateTime(2026, 12, 17, 9));
      await db.customStatement('DELETE FROM day_plan_exercises');
      await db.customStatement('DELETE FROM day_plans');
    },
  };

  for (final MapEntry(key: name, value: seed) in states.entries) {
    for (final size in phones) {
      for (final text in textScales) {
        testWidgets('$name fits ${size.width.toInt()}×${size.height.toInt()} '
            'at $text', (t) async {
          await t.runAsync(seed);
          await pump(t, size: size, text: text);
          expect(t.takeException(), isNull);
          // Scroll to the end, so every part is laid out.
          for (var i = 0; i < 6; i++) {
            await t.drag(find.byType(ListView), const Offset(0, -500));
            await t.pumpAndSettle();
          }
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}
