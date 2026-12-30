import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/today_view.dart';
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

  for (final (sessions, headline) in [
    (4, 'of 5'),
    (5, 'of 5'),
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
      final words = find.text('workouts\nthis week');
      expect(words, findsOneWidget);
      double top(Finder f) => t.getTopLeft(f).dy;
      expect(
        top(words),
        greaterThan(top(find.byKey(const Key('week-headline')))),
      );
      // The week's figures are beside the count, not below the words.
      expect(
        t.getRect(find.textContaining('kg moved')).left,
        greaterThan(t.getRect(words).right),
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
      Color? fill(int n) {
        final box = t.widget<Container>(find.byKey(Key('week-block-$n')));
        return (box.decoration! as BoxDecoration).color;
      }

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

  testWidgets('the week\'s figures sit to the right of the count', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      await session(push, DateTime(2026, 12, 14, 9));
    });
    await pump(t);
    final count = t.getRect(find.byKey(const Key('week-headline')));
    final words = t.getRect(find.text('workouts\nthis week'));
    final stackBottom = t.getRect(find.byKey(const Key('week-block-1'))).bottom;
    for (final label in ['kg moved', 'sets reached 8 reps']) {
      final figure = t.getRect(find.text(label));
      expect(figure.left, greaterThan(words.right), reason: label);
      // Beside the blocks and the count, not on a line of their own.
      expect(figure.bottom, greaterThan(count.top), reason: label);
      expect(figure.top, lessThan(stackBottom), reason: label);
    }
  });

  testWidgets('a rest day past the goal still says "6 this week"', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      for (var i = 0; i < 6; i++) {
        await session(upper, DateTime(2026, 12, 14 + i % 4, 8 + i));
      }
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Rest');
    expect(textOf(t, 'week-headline'), 'Nothing to beat today');
    expect(find.text('6 this week'), findsOneWidget);
    expect(find.text('workouts this week'), findsNothing);
  });

  testWidgets('without a split there is no day number or split line', (t) async {
    await t.runAsync(() async => trainedBefore(await plan('Push')));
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
      await trainedBefore();
    });
    await pump(t);
    expect(find.text('Today\'s workout'), findsOneWidget);
    expect(find.byKey(const Key('split-day-0-current')), findsOneWidget);
    expect(find.byKey(const Key('split-day-8')), findsOneWidget);
  });

  testWidgets('without a split every plan can be picked', (t) async {
    late int pull;
    await t.runAsync(() async {
      await plan('Push');
      pull = await plan('Pull');
      await session(pull, DateTime(2026, 12, 14, 9));
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Push');
    await t.tap(find.byKey(const Key('split-day-1')));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
    expect(textOf(t, 'today-title'), 'Pull');
    expect(find.text('Your pick'), findsOneWidget);
    // Its own targets, and Start opens it.
    expect(find.text('Last 40×10'), findsOneWidget);
    await t.tap(find.byKey(const Key('start-workout')));
    await t.pumpAndSettle();
    expect(t.widget<WorkoutScreen>(find.byType(WorkoutScreen)).planId, pull);
  });

  testWidgets('a rest day cannot be picked, tapping today ends the pick', (
    t,
  ) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, lower]);
      await trainedBefore();
    });
    await pump(t);
    await t.tap(find.byKey(const Key('split-day-1')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(textOf(t, 'today-title'), 'Upper');
    await t.tap(find.byKey(const Key('split-day-2')));
    await t.pumpAndSettle();
    expect(textOf(t, 'today-title'), 'Lower');
    await t.tap(find.byKey(const Key('split-day-0')));
    await t.pumpAndSettle();
    expect(textOf(t, 'today-title'), 'Upper');
    expect(find.text('Your pick'), findsNothing);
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
    expect(find.text('Rest day'), findsOneWidget);
    expect(find.text('1 of 5 this week'), findsOneWidget);
    expect(find.text('workouts this week'), findsNothing);
    expect(find.text('Next: Lower'), findsOneWidget);
    expect(find.text('1 exercise'), findsOneWidget);
    expect(find.text('In 2 days'), findsOneWidget);
    expect(find.byKey(const Key('rest-marker')), findsOneWidget);
  });

  /// Finished in the morning of today.
  Future<void> doneToday(int planId) async {
    final at = DateTime(2026, 12, 18, 9);
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, exercise, 40, 10, at);
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
  }

  /// Whether the chip of day [i] has a tick.
  bool ticked(int i) => find
      .descendant(
        of: find.byWidgetPredicate((w) {
          final key = w.key;
          return key == Key('split-day-$i') ||
              key == Key('split-day-$i-current');
        }),
        matching: find.byIcon(Icons.check),
      )
      .evaluate()
      .isNotEmpty;

  testWidgets('every day done this week is ticked', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      final legs = await plan('Legs');
      await db.saveSplit(name: 'PPL', days: [push, pull, legs]);
      await session(push, DateTime(2026, 12, 14, 9));
      await session(pull, DateTime(2026, 12, 15, 9));
    });
    await pump(t);
    expect([for (var i = 0; i < 3; i++) ticked(i)], [true, true, false]);
    expect(find.byKey(const Key('split-day-2-current')), findsOneWidget);
  });

  testWidgets('today\'s unfinished workout gets no tick', (t) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      await db.saveSplit(name: 'PP', days: [push, pull]);
      await session(push, DateTime(2026, 12, 17, 9));
      await session(pull, DateTime(2026, 12, 18, 9));
    });
    await pump(t);
    expect([ticked(0), ticked(1)], [true, false]);
  });

  testWidgets('with no split, the plans trained this week are ticked', (
    t,
  ) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      await plan('Legs');
      await session(push, DateTime(2026, 12, 13, 9));
      await session(pull, DateTime(2026, 12, 15, 9));
    });
    await pump(t);
    expect([for (var i = 0; i < 3; i++) ticked(i)], [false, true, false]);
  });

  testWidgets('the chips open with today\'s at the left', (t) async {
    await t.runAsync(() async {
      final ids = [
        for (final name in [
          'Upper body strength',
          'Lower body and core',
          'Arms and shoulders',
          'Back and biceps',
          'Legs and glutes',
        ])
          await plan(name),
      ];
      await db.saveSplit(name: 'Five', days: ids);
      await session(ids[0], DateTime(2026, 12, 14, 9));
      await session(ids[1], DateTime(2026, 12, 15, 9));
    });
    await pump(t, size: Size(phones.first.width, 2400));
    final chip = find.descendant(
      of: find.byKey(const Key('split-day-2-current')),
      matching: find.byType(InkWell),
    );
    expect(t.getRect(chip).left, closeTo(Tokens.side, 0.5));
  });

  testWidgets('after today\'s workout Today shows it, then the next one', (
    t,
  ) async {
    await t.runAsync(() async {
      final push = await plan('Push');
      final pull = await plan('Pull');
      await db.saveSplit(name: 'PP', days: [push, pull]);
      await doneToday(push);
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Push');
    expect(find.text('Done today'), findsOneWidget);
    expect(find.text('1 set'), findsOneWidget);
    expect(find.text('400 kg moved'), findsOneWidget);
    expect(find.byKey(const Key('split-day-0-current')), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNWidgets(2)); // week row and day
    expect(find.text('Next: Pull'), findsOneWidget);
    expect(find.text('Tomorrow'), findsOneWidget);
    expect(find.text('What to beat'), findsOneWidget);
    // It is over: nothing asks to go on with it or to start it again.
    expect(find.byKey(const Key('continue-workout')), findsNothing);
    expect(find.byKey(const Key('start-workout')), findsNothing);
    expect(find.byKey(const Key('reopen-workout')), findsOneWidget);
    // A second workout is one tap away.
    await t.tap(find.byKey(const Key('split-day-1')));
    await t.pumpAndSettle();
    expect(textOf(t, 'today-title'), 'Pull');
    expect(find.byKey(const Key('start-workout')), findsOneWidget);
  });

  testWidgets('trained today with rest next, the next plan is in 2 days', (
    t,
  ) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, lower]);
      await doneToday(upper);
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Upper');
    expect(textOf(t, 'week-headline'), 'of 5');
    expect(find.text('Next: Lower'), findsOneWidget);
    expect(find.text('In 2 days'), findsOneWidget);
    expect(find.byKey(const Key('rest-marker')), findsNothing);
  });

  testWidgets('a workout outside the split is shown without a day', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final arms = await plan('Arms');
      await db.saveSplit(name: 'U', days: [upper, null]);
      await doneToday(arms);
    });
    await pump(t);
    expect(textOf(t, 'today-title'), 'Arms');
    expect(find.byKey(const Key('split-day-0')), findsOneWidget);
    expect(find.text('Next: Upper'), findsOneWidget);
    expect(find.text('Tomorrow'), findsNothing);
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

  testWidgets('a rest day at the goal says "5 for 5 this week"', (t) async {
    await t.runAsync(() async {
      final upper = await plan('Upper');
      final lower = await plan('Lower');
      await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
      for (var i = 0; i < 5; i++) {
        await session(upper, DateTime(2026, 12, 14 + i % 4, 8 + i));
      }
    });
    await pump(t);
    expect(find.text('5 for 5 this week'), findsOneWidget);
    expect(find.text('workouts this week'), findsNothing);
  });

  for (final size in phones) {
    for (final text in textScales) {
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
        expectInside(t, find.text('workouts\nthis week'), size);
        for (final words in [
          '1,199,400',
          'kg moved',
          '100%',
          'sets reached 8 reps',
        ]) {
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
