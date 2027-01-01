import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/sheen.dart';
import 'package:tracker/ui/workout_screen.dart';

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

  /// A workout long ago that leaves [plan]'s exercises and the split alone, so
  /// Today is past the first day.
  Future<void> trainedBefore([int? planId]) async {
    final other = (await db.catalogue()).last.id;
    final at = DateTime(2026, 11, 2, 9);
    final w = await db.startWorkout(planId ?? await plan('Other'), at);
    await db.logSet(w, other, 40, 10, at);
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  Finder inCard(String text) => find.descendant(
    of: find.byKey(const Key('today-card')),
    matching: find.text(text),
  );

  for (final (sessions, headline) in [
    (4, '4 of 5'),
    (5, '5 of 5'),
    (6, '6'),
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
      final words = find.text('workouts this week');
      expect(words, findsOneWidget);
      double top(Finder f) => t.getTopLeft(f).dy;
      expect(
        top(words),
        greaterThan(top(find.byKey(const Key('week-headline')))),
      );
    });
  }

  for (final (sessions, filled) in [(2, 2), (6, 5)]) {
    testWidgets('$sessions sessions fill $filled blocks, 1 at the bottom', (
      t,
    ) async {
      await t.runAsync(() async {
        final push = await plan('Push');
        for (var i = 0; i < sessions; i++) {
          await session(push, DateTime(2026, 12, 14 + i % 5, 8 + i));
        }
      });
      await pump(t);
      Color fill(int n) => t
          .widget<Sheen>(
            find
                .ancestor(
                  of: find.byKey(Key('week-block-$n')),
                  matching: find.byType(Sheen),
                )
                .first,
          )
          .color;

      for (var n = 1; n <= 5; n++) {
        expect(fill(n), n <= filled ? Tokens.accent : Tokens.control);
      }
      expect(find.byKey(const Key('week-block-6')), findsNothing);
      double top(int n) => t.getTopLeft(find.byKey(Key('week-block-$n'))).dy;
      for (var n = 2; n <= 5; n++) {
        expect(top(n), lessThan(top(n - 1)));
      }
    });
  }

  testWidgets('the blocks sit to the right of the count', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      await session(push, DateTime(2026, 12, 14, 9));
    });
    await pump(t);
    final count = t.getRect(find.byKey(const Key('week-headline')));
    final words = t.getRect(find.text('workouts this week'));
    for (var n = 1; n <= 5; n++) {
      final block = t.getRect(find.byKey(Key('week-block-$n')));
      expect(block.left, greaterThan(words.right), reason: '$n');
      expect(block.left, greaterThan(count.right), reason: '$n');
    }
    // Beside the count, not on a line of their own.
    final top = t.getRect(find.byKey(const Key('week-block-5'))).top;
    final bottom = t.getRect(find.byKey(const Key('week-block-1'))).bottom;
    expect(bottom, greaterThan(count.top));
    expect(top, lessThan(words.bottom));
  });

  testWidgets('a rest day past the goal still says "6"', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      for (var i = 0; i < 6; i++) {
        await session(upper, DateTime(2026, 12, 14 + i % 4, 8 + i));
      }
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest day');
    expect(textOf(t, 'week-headline'), '6');
    expect(find.text('workouts this week'), findsOneWidget);
  });

  testWidgets('without a split there is no day number or split line', (t) async {
    await t.runAsync(() async => trainedBefore(await plan('Push')));
    await pump(t);
    expect(find.textContaining('Day '), findsNothing);
    expect(find.byKey(const Key('split-day-0-current')), findsNothing);
    expect(inCard('1 exercise'), findsOneWidget);
    // The one exercise was never done.
    expect(inCard('New'), findsOneWidget);
  });

  testWidgets('a nine day split suggests its first plan', (t) async {
    await t.runAsync(() async {
      final ids = [for (var i = 0; i < 7; i++) await plan('Plan $i')];
      await db.saveSplit(
        name: 'Nine',
        days: [...ids.take(4), null, ...ids.skip(4), null],
      );
      await trainedBefore();
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Plan 0');
    expect(inCard('Today'), findsOneWidget);
  });

  testWidgets('without a split the plan trained longest ago is suggested', (
    t,
  ) async {
    late int push;
    await t.runAsync(() async {
      push = await plan('Push');
      final pull = await plan('Pull');
      await session(pull, DateTime(2026, 12, 14, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Push');
    await t.tap(find.byKey(const Key('start-workout')));
    await t.pumpAndSettle();
    expect(t.widget<WorkoutScreen>(find.byType(WorkoutScreen)).planId, push);
  });

  testWidgets('a split goes on after the days trained this week', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      final legs = await plan('Legs');
      await db.saveSplit(name: 'PPL', days: [push, pull, legs]);
      await session(push, DateTime(2026, 12, 14, 9));
      await session(pull, DateTime(2026, 12, 15, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Legs');
  });

  testWidgets('a rest day says when the next plan is', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      await session(upper, DateTime(2026, 12, 17, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest day');
    expect(textOf(t, 'week-headline'), '1 of 5');
    expect(inCard('Lower is in 2 days, with 1 exercise.'), findsOneWidget);
    expect(inCard('Train it today'), findsOneWidget);
  });

  /// Finished in the morning of today.
  Future<void> doneToday(int planId) async {
    final at = DateTime(2026, 12, 18, 9);
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, exercise, 40, 10, at);
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
  }

  testWidgets('after today\'s workout Today shows it', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      await db.saveSplit(name: 'PP', days: [push, pull]);
      await doneToday(push);
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Push');
    expect(inCard('Done today'), findsOneWidget);
    expect(inCard('1'), findsOneWidget);
    expect(inCard('set'), findsOneWidget);
    expect(inCard('400 kg'), findsOneWidget);
    expect(inCard('moved'), findsOneWidget);
    // It is over: nothing asks to go on with it or to start it again.
    expect(find.byKey(const Key('continue-workout')), findsNothing);
    expect(find.byKey(const Key('start-workout')), findsNothing);
    expect(find.byKey(const Key('reopen-workout')), findsOneWidget);
  });

  testWidgets('a workout outside the split is shown', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final arms = await plan('Arms');
      await db.saveSplit(name: 'U', days: [upper, null]);
      await doneToday(arms);
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Arms');
    expect(inCard('Done today'), findsOneWidget);
  });

  testWidgets('a workout that was cut short can be continued', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      await session(push, DateTime(2026, 12, 18, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Push');
    expect(find.text('Not finished yet'), findsOneWidget);
    expect(find.byKey(const Key('continue-workout')), findsOneWidget);
    expect(find.byKey(const Key('reopen-workout')), findsNothing);
  });

  testWidgets('with no plan it asks for one', (t) async {
    await pump(t);
    expect(find.byKey(const Key('today-no-plan')), findsOneWidget);
    expect(find.text('No plan yet'), findsOneWidget);
    expect(find.text('Pick a ready plan'), findsOneWidget);
    expect(find.text('Build my own'), findsOneWidget);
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
    expect(find.text('No plan yet'), findsOneWidget);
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

  testWidgets('a rest day at the goal says "5 of 5"', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      for (var i = 0; i < 5; i++) {
        await session(upper, DateTime(2026, 12, 14 + i % 4, 8 + i));
      }
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest day');
    expect(textOf(t, 'week-headline'), '5 of 5');
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('the lines under a big week stay on the screen '
          '${size.width.toInt()}×${size.height.toInt()} at $text', (t) async {
        await t.runAsync(() async {
          final push = await plan('Push');
          for (var i = 0; i < 12; i++) {
            final at = DateTime(2026, 12, 14 + i % 4, 8 + i);
            final w = await db.startWorkout(push, at);
            await db.logSet(w, exercise, 999.5, 100, at);
          }
        });
        await pump(t, size: size, text: text);
        expect(t.takeException(), isNull);
        expect(textOf(t, 'week-headline'), '12');
        expectInside(t, find.text('workouts this week'), size);
        // The big total is in the weeks pop-up.
        await t.ensureVisible(find.byKey(const Key('week-chain')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('week-chain')));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final words in ['1,199,400 kg', 'moved in total']) {
          expect(find.text(words), findsOneWidget);
          expectInside(t, find.text(words), size);
        }
      });
    }
  }

  /// Every state that has its own layout, with long names and old sessions.
  final states = <String, Future<void> Function()>{
    'past the weekly goal': () async {
      final long = await plan(longName);
      for (var i = 0; i < 6; i++) {
        await session(long, DateTime(2026, 12, 14 + i % 4, 8 + i));
      }
    },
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
      await session(other, DateTime(2026, 12, 17, 9));
    },
    'a finished day': () async {
      final long = await plan(longName);
      final other = await plan('Lower body and core work');
      await db.saveSplit(name: longName, days: [other, null, long, other]);
      await doneToday(long);
    },
    'a day before any workout': () async {
      final long = await plan(longName);
      await db.saveSplit(name: longName, days: [long, null, long]);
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
      for (final text in textScalesOn(size)) {
        testWidgets('$name fits ${size.width.toInt()}×${size.height.toInt()} '
            'at $text', (t) async {
          await t.runAsync(seed);
          await pump(t, size: size, text: text);
          expect(t.takeException(), isNull);
          // Scroll to the end, so every part is laid out.
          for (var i = 0; i < 6; i++) {
            await t.drag(find.byType(Scrollable).first, const Offset(0, -500));
            await t.pumpAndSettle();
          }
          expect(t.takeException(), isNull);
        });
      }
    }
  }
}
