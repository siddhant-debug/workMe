import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/session_screen.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late List<Exercise> ex;
  late int push;
  late int pull;
  late int upper;

  // Thursday 17 Dec 2026.
  final now = DateTime(2026, 12, 17, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).take(3).toList();
    push = await db.createPlan('Push day', [ex[0].id, ex[1].id]);
    pull = await db.createPlan('Second pull day', [ex[2].id]);
    upper = await db.createPlan('Upper', [ex[0].id]);
  });
  tearDown(() => db.close());

  /// Monday to Sunday: push, pull, rest, push, pull, rest, rest.
  Future<int> follow({List<int?>? days, String name = 'PPL'}) async {
    final id = await db.saveSplit(
      name: name,
      days: days ?? [push, pull, null, push, pull, null, null],
    );
    await db.setActiveSplit(id);
    return id;
  }

  /// One logged set of [planId] on [day] December.
  Future<void> train(int planId, int day, {double kg = 40, int hour = 9}) async {
    final at = DateTime(2026, 12, day, hour);
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, ex[0].id, kg, 10, at.add(const Duration(minutes: 5)));
    await db.finishWorkout(w, at.add(const Duration(minutes: 30)));
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pumpAndSettle();
    }
  }

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(390, 1400),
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
          home: const Scaffold(body: PlansView()),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> tab(WidgetTester t, String name) async {
    await t.tap(find.byKey(Key('workout-tab-$name')));
    await settle(t);
  }

  Finder inDay(int weekday, String text) => find.descendant(
    of: find.byKey(Key('week-day-$weekday')),
    matching: find.text(text),
  );

  Finder inCard(String text) => find.descendant(
    of: find.byKey(const Key('next-card')),
    matching: find.text(text),
  );

  group('This week', () {
    testWidgets('shows what was trained, the next card and what is left', (
      t,
    ) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 7);
        await train(push, 14, kg: 50);
        await train(pull, 15);
      });
      await open(t);
      expect(find.text('PPL'), findsOneWidget);
      expect(find.text('2 of 5 done'), findsOneWidget);
      expect(inDay(1, 'Push day'), findsOneWidget);
      expect(inDay(1, '+25%'), findsOneWidget);
      expect(inDay(2, 'Second pull day'), findsOneWidget);
      expect(inDay(3, 'Rest'), findsOneWidget);
      // Today is the next one: the card stands in its row.
      expect(find.byKey(const Key('week-day-4')), findsNothing);
      expect(inCard('Next, today'), findsOneWidget);
      expect(inCard('Push day'), findsOneWidget);
      expect(inCard('2 exercises'), findsOneWidget);
      expect(inDay(5, 'Second pull day'), findsOneWidget);
      expect(inDay(5, '1 exercise'), findsOneWidget);
      expect(inDay(6, 'Rest'), findsOneWidget);
    });

    testWidgets('after training today the card names the day to come', (
      t,
    ) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 14);
        await train(pull, 15);
        await train(push, 17);
      });
      await open(t);
      expect(inDay(4, 'Push day'), findsOneWidget);
      expect(inCard('Next, Friday'), findsOneWidget);
      expect(inCard('Second pull day'), findsOneWidget);
    });

    testWidgets('Start it now opens that plan', (t) async {
      await t.runAsync(follow);
      await open(t);
      await t.tap(find.byKey(const Key('start-next')));
      await settle(t);
      expect(find.byType(WorkoutScreen), findsOneWidget);
    });

    testWidgets('with no followed split it sends you to Splits', (t) async {
      await open(t);
      expect(find.text('Pick a split'), findsOneWidget);
      await t.tap(find.text('Go to Splits'));
      await settle(t);
      expect(find.byKey(const Key('new-split')), findsOneWidget);
    });
  });

  group('a done day', () {
    Finder chevron(String row) => find.descendant(
      of: find.byKey(Key(row)),
      matching: find.byIcon(Icons.chevron_right),
    );

    testWidgets('opens that session', (t) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 14, kg: 40);
        await train(pull, 15, kg: 60);
      });
      await open(t);
      expect(chevron('week-day-1'), findsOneWidget);
      await t.tap(inDay(2, 'Second pull day'));
      await settle(t);
      expect(find.byType(SessionScreen), findsOneWidget);
      expect(find.text('600 kg'), findsWidgets);
      expect(find.text('Second pull day'), findsOneWidget);
    });

    testWidgets('two sessions in a day have a row each', (t) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 14);
        await train(pull, 14, kg: 60, hour: 18);
      });
      await open(t);
      expect(inDay(1, 'Push day'), findsOneWidget);
      expect(inDay(1, 'Mon'), findsOneWidget);
      final second = find.byKey(const Key('week-day-1-2'));
      expect(
        find.descendant(of: second, matching: find.text('Second pull day')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('Mon')),
        findsNothing,
      );
      await t.tap(second);
      await settle(t);
      expect(find.text('600 kg'), findsWidgets);
    });

    testWidgets('rest days and days to come do nothing', (t) async {
      await t.runAsync(follow);
      await open(t);
      for (final row in ['week-day-5', 'week-day-6']) {
        expect(chevron(row), findsNothing);
        await t.tap(find.byKey(Key(row)));
        await settle(t);
        expect(find.byType(SessionScreen), findsNothing);
      }
    });

    testWidgets('deleting the session brings you back to the week', (t) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 14);
      });
      await open(t);
      await t.tap(inDay(1, 'Push day'));
      await settle(t);
      await t.tap(find.byTooltip('Options for Push day session'));
      await settle(t);
      await t.tap(find.text('Delete session'));
      await settle(t);
      await t.tap(find.text('Delete session').last);
      await settle(t);
      expect(find.byType(SessionScreen), findsNothing);
      expect(find.text('0 of 5 done'), findsOneWidget);
    });
  });

  group('Plans', () {
    testWidgets('groups them by the followed split', (t) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 16);
      });
      await open(t);
      await tab(t, 'plans');
      expect(find.text('In your split'), findsOneWidget);
      expect(find.text('2 plans'), findsOneWidget);
      expect(find.text('Not in your split'), findsOneWidget);
      expect(find.text('2 exercises · yesterday'), findsOneWidget);
      expect(find.text('1 exercise · never trained'), findsNWidgets(2));
      expect(
        t.getTopLeft(find.text('Upper')).dy,
        greaterThan(t.getTopLeft(find.text('Not in your split')).dy),
      );
    });

    testWidgets('with no split they are one list', (t) async {
      await open(t);
      await tab(t, 'plans');
      expect(find.text('Your plans'), findsOneWidget);
      expect(find.text('3 plans'), findsOneWidget);
    });

    testWidgets('a row and its play button start the plan', (t) async {
      await open(t);
      await tab(t, 'plans');
      await t.tap(find.byTooltip('Start Upper'));
      await settle(t);
      expect(find.byType(WorkoutScreen), findsOneWidget);
    });

    testWidgets('delete asks first, then removes the plan', (t) async {
      await open(t);
      await tab(t, 'plans');
      await t.tap(find.byTooltip('Options for Upper'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete plan'));
      await settle(t);
      expect(find.text('Upper'), findsNothing);
    });
  });

  group('Splits', () {
    testWidgets('the followed one shows its counts and a box a day', (t) async {
      final semantics = t.ensureSemantics();
      await t.runAsync(follow);
      await open(t);
      await tab(t, 'splits');
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('4 workouts, 3 rest days'), findsOneWidget);
      expect(find.text('Push'), findsNWidgets(2));
      expect(find.text('Pull'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel('Tuesday, Second pull day'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Wednesday, Rest'), findsOneWidget);
      expect(find.byKey(const Key('edit-split')), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('a split that is not a week numbers its days', (t) async {
      final semantics = t.ensureSemantics();
      await t.runAsync(() => follow(days: [push, null, upper]));
      await open(t);
      await tab(t, 'splits');
      expect(find.bySemanticsLabel('Day 3, Upper'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('Follow switches the split, and delete removes one', (t) async {
      late int other;
      await t.runAsync(() async {
        await follow();
        other = await db.saveSplit(name: 'Upper Lower', days: [upper, null]);
      });
      await open(t);
      await tab(t, 'splits');
      expect(find.text('Other splits'), findsOneWidget);
      await t.tap(find.text('Follow'));
      await settle(t);
      expect((await t.runAsync(db.activeSplit))!.id, other);
      await t.tap(find.byTooltip('Options for PPL'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      await t.tap(find.text('Delete split'));
      await settle(t);
      expect(find.text('PPL'), findsNothing);
    });
  });

  group('review fixes', () {
    test('Today and This week agree over a rest that crosses Sunday', () async {
      await follow(days: [push, pull, null, upper, push, null, null]);
      await train(pull, 19);
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          // Sunday.
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 20, 12)),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(todayStatsProvider, (_, _) {});
      addTearDown(sub.close);
      final stats = await container.read(todayStatsProvider.future);
      // Monday starts the week again.
      expect(stats.next!.plan.id, push);
      expect(stats.restDays, 1);
    });

    testWidgets('a screen reader hears done, to come and the chosen tab', (
      t,
    ) async {
      final semantics = t.ensureSemantics();
      await t.runAsync(() async {
        await follow();
        await train(push, 14);
      });
      await open(t);
      expect(find.bySemanticsLabel(RegExp('Mon[\\s\\S]*Done')), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Sat[\\s\\S]*To come')),
        findsOneWidget,
      );
      expect(
        t.getSemantics(find.byKey(const Key('workout-tab-week'))),
        isSemantics(isButton: true, isSelected: true),
      );
      expect(
        t.getSemantics(find.byKey(const Key('workout-tab-plans'))),
        isSemantics(isButton: true, isSelected: false),
      );
      semantics.dispose();
    });

    testWidgets('a session never finished shows no change', (t) async {
      await t.runAsync(() async {
        await follow();
        await train(push, 7);
        final at = DateTime(2026, 12, 14, 9);
        final w = await db.startWorkout(push, at);
        await db.logSet(w, ex[0].id, 10, 10, at);
      });
      await open(t);
      expect(inDay(1, 'Push day'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('a next workout a week or more away has its date', (t) async {
      await t.runAsync(() async {
        await follow(days: [push, ...List<int?>.filled(9, null)]);
        await train(push, 17);
      });
      await open(t);
      expect(inCard('Next, Sun 27 Dec'), findsOneWidget);
    });

    testWidgets('large text keeps a split name readable beside Follow', (
      t,
    ) async {
      await t.runAsync(() async {
        await follow();
        await db.saveSplit(name: 'Upper lower split', days: [upper, null]);
      });
      await open(t, size: const Size(320, 1400), text: 1.4);
      await tab(t, 'splits');
      expect(
        t.getSize(find.text('Upper lower split')).width,
        greaterThan(150),
      );
    });
  });

  testWidgets('a sideways swipe moves between the three tabs', (t) async {
    await t.runAsync(follow);
    await open(t);
    Future<void> swipe(double dx) async {
      await t.fling(find.byType(ListView), Offset(dx, 0), 1000);
      await settle(t);
    }

    await swipe(300);
    expect(find.byKey(const Key('next-card')), findsOneWidget);
    await swipe(-300);
    expect(find.byKey(const Key('new-plan')), findsOneWidget);
    await swipe(-300);
    expect(find.byKey(const Key('new-split')), findsOneWidget);
    await swipe(-300);
    expect(find.byKey(const Key('new-split')), findsOneWidget);
    await swipe(300);
    expect(find.byKey(const Key('new-plan')), findsOneWidget);
  });

  testWidgets('with no plans there is only New plan', (t) async {
    await t.runAsync(() async {
      for (final p in await db.allDayPlans()) {
        await db.deletePlan(p.id);
      }
    });
    await open(t);
    expect(find.byKey(const Key('new-plan')), findsOneWidget);
    expect(find.byKey(const Key('workout-tab-week')), findsNothing);
    expect(find.byTooltip('Muscle guide'), findsOneWidget);
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('every tab fits ${size.width.toInt()}×'
          '${size.height.toInt()} at $text', (t) async {
        await t.runAsync(() async {
          await follow(name: longName);
          await db.saveSplit(
            name: 'Nine',
            days: [push, pull, null, upper, push, pull, null, upper, null],
          );
          await db.createPlan(longName, [ex[0].id]);
          await train(push, 14);
          await train(push, 15);
        });
        await open(t, size: size, text: text);
        for (final name in ['week', 'plans', 'splits']) {
          await tab(t, name);
          expect(t.takeException(), isNull, reason: name);
          await t.drag(find.byType(ListView), const Offset(0, -2000));
          await settle(t);
          expect(t.takeException(), isNull, reason: '$name scrolled');
          await t.drag(find.byType(ListView), const Offset(0, 4000));
          await settle(t);
        }
      });
    }
  }
}
