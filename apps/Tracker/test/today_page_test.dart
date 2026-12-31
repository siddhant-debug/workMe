import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/session_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';

/// Today as the canvas draws it: the week, the chain box with its pop-up, and
/// one card for today.
void main() {
  late AppDatabase db;
  late List<int> exercises;

  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    exercises = [for (final e in (await db.catalogue()).take(4)) e.id];
  });
  tearDown(() => db.close());

  Future<int> session(
    int planId,
    DateTime at, {
    int sets = 1,
    bool finished = true,
  }) async {
    final w = await db.startWorkout(planId, at);
    for (var i = 0; i < sets; i++) {
      await db.logSet(w, exercises.first, 40, 10, at);
    }
    if (finished) {
      await db.finishWorkout(w, at.add(const Duration(minutes: 46)));
    }
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await t.pumpAndSettle();
    }
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1.0,
    String? theme,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    if (theme != null) Tokens.use(theme);
    addTearDown(() => Tokens.use('ultraviolet'));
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

  Finder key(String k) => find.byKey(Key(k));
  Finder inCard(String text) =>
      find.descendant(of: key('today-card'), matching: find.text(text));

  Future<void> tap(WidgetTester t, String k) async {
    await t.ensureVisible(key(k));
    await t.tap(key(k));
    await settle(t);
  }

  testWidgets('before training: the plan, three targets and Start', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 9, 9));
    });
    await pump(t);
    expect(inCard('Today'), findsOneWidget);
    expect(inCard('4 exercises'), findsOneWidget);
    expect(inCard('Push'), findsOneWidget);
    final names = await t.runAsync(() => db.catalogue());
    for (var i = 0; i < 3; i++) {
      expect(inCard(names![i].name), findsOneWidget);
    }
    expect(inCard(names![3].name), findsNothing);
    // One exercise has a last time, so a target; the others are new.
    expect(inCard('New'), findsNWidgets(2));
    expect(find.text('Beat last time'), findsNothing);
    await tap(t, 'start-workout');
    expect(find.byType(WorkoutScreen), findsOneWidget);
  });

  testWidgets('done: the change on last time, the figures, See and Reopen', (
    t,
  ) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 9, 9), sets: 2);
      await session(push, DateTime(2026, 12, 16, 9), sets: 3);
    });
    await pump(t);
    expect(inCard('Done today'), findsOneWidget);
    expect(inCard('+50% on last time'), findsOneWidget);
    expect(inCard('1,200 kg'), findsOneWidget);
    expect(inCard('3'), findsOneWidget);
    expect(inCard('46 min'), findsOneWidget);
    expect(key('reopen-workout'), findsOneWidget);
    expect(key('start-workout'), findsNothing);
    expect(find.textContaining('Next:'), findsNothing);
    await tap(t, 'see-workout');
    expect(find.byType(SessionScreen), findsOneWidget);
  });

  testWidgets('deleting from See workout takes it off Today', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 9, 9));
      await session(push, DateTime(2026, 12, 16, 9));
    });
    await pump(t);
    await tap(t, 'see-workout');
    await t.tap(find.byTooltip('Options for Push session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Delete session'));
    await settle(t);
    expect(find.byType(SessionScreen), findsNothing);
    expect(inCard('Done today'), findsNothing);
    expect(key('reopen-workout'), findsNothing);
    expect(key('start-workout'), findsOneWidget);
  });

  testWidgets('the chain box is read out as a button', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 9, 9));
    });
    await pump(t);
    expect(
      t.getSemantics(key('week-chain')),
      isSemantics(isButton: true, hint: 'Opens your weeks'),
    );
  });

  testWidgets('Reopen is set like See workout', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 16, 9));
    });
    await pump(t);
    double size(String words) => t
        .renderObject<RenderParagraph>(find.text(words))
        .text
        .style!
        .fontSize!;
    expect(size('Reopen'), size('See workout'));
  });

  testWidgets('Reopen goes back into the workout', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 16, 9));
    });
    await pump(t);
    await tap(t, 'reopen-workout');
    expect(find.byType(WorkoutScreen), findsOneWidget);
  });

  testWidgets('unfinished: the figures and Continue', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 16, 9), finished: false);
    });
    await pump(t);
    expect(inCard('Not finished yet'), findsOneWidget);
    expect(inCard('400 kg'), findsOneWidget);
    expect(find.text('time'), findsNothing);
    expect(key('see-workout'), findsNothing);
    await tap(t, 'continue-workout');
    expect(find.byType(WorkoutScreen), findsOneWidget);
  });

  testWidgets('rest day: what is tomorrow, and train it today', (t) async {
    await t.runAsync(() async {
      final pull = await db.createPlan('Pull', exercises);
      final split = await db.saveSplit(name: 'Mine', days: [pull, null, pull]);
      await db.setActiveSplit(split);
      await session(pull, DateTime(2026, 12, 15, 9));
    });
    await pump(t);
    expect(inCard('Rest day'), findsOneWidget);
    expect(inCard('Tomorrow is Pull, with 4 exercises.'), findsOneWidget);
    await tap(t, 'start-workout');
    expect(find.byType(WorkoutScreen), findsOneWidget);
  });

  testWidgets('the week has one row of days, which does not swipe', (t) async {
    await t.runAsync(() async {
      final push = await db.createPlan('Push', exercises);
      await session(push, DateTime(2026, 12, 14, 9));
    });
    await pump(t);
    expect(key('day-done-12-14'), findsOneWidget);
    expect(find.byType(PageView), findsNothing);
    expect(find.text('kg moved'), findsNothing);
    expect(find.textContaining('sets reached'), findsNothing);
  });

  testWidgets('the chain box opens the weeks', (t) async {
    await t.runAsync(() async {
      await db.putSetting('weeklyGoal', '2');
      final push = await db.createPlan('Push', exercises);
      for (final d in [7, 8, 14]) {
        await session(push, DateTime(2026, 12, d, 9));
      }
    });
    await pump(t);
    await tap(t, 'week-chain');
    Finder inDialog(String text) =>
        find.descendant(of: key('weeks-dialog'), matching: find.text(text));
    expect(inDialog('1 week in a row'), findsOneWidget);
    expect(inDialog('1 more workout this week makes it 2.'), findsOneWidget);
    expect(inDialog('Now'), findsOneWidget);
    expect(inDialog('16 Nov'), findsOneWidget);
    expect(inDialog('1 of 2'), findsOneWidget);
    expect(inDialog('2 of 2'), findsOneWidget);
    expect(inDialog('0 of 2'), findsNWidgets(3));
    expect(inDialog('3'), findsOneWidget);
    expect(inDialog('days trained'), findsOneWidget);
    expect(inDialog('1,200 kg'), findsOneWidget);
    expect(inDialog('moved in total'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await settle(t);
    expect(key('weeks-dialog'), findsNothing);
  });

  for (final (name, size, text) in [
    ('small phone', const Size(320, 568), 1.0),
    ('large text', const Size(320, 568), 2.0),
    ('tall phone', const Size(430, 932), 1.0),
  ]) {
    for (final done in [false, true]) {
      testWidgets('fits a $name, ${done ? 'done' : 'before training'}', (
        t,
      ) async {
        await t.runAsync(() async {
          final push = await db.createPlan(
            'Legs and triceps and more',
            exercises,
          );
          await session(push, DateTime(2026, 12, 9, 9));
          if (done) await session(push, DateTime(2026, 12, 16, 9), sets: 18);
        });
        await pump(t, size: size, text: text);
        expect(t.takeException(), isNull);
        final button = done ? 'see-workout' : 'start-workout';
        await t.ensureVisible(key(button));
        await t.pumpAndSettle();
        expect(key(button).hitTestable(), findsOneWidget);
        await tap(t, 'week-chain');
        expect(t.takeException(), isNull);
      });
    }
  }

  for (final theme in [
    'ultraviolet',
    'orange',
    'yellow',
    'lime',
    'tangerine',
    'redgold',
  ]) {
    testWidgets('draws in the $theme theme', (t) async {
      await t.runAsync(() async {
        final push = await db.createPlan('Push', exercises);
        await session(push, DateTime(2026, 12, 16, 9));
      });
      await pump(t, theme: theme);
      expect(t.takeException(), isNull);
      expect(inCard('Done today'), findsOneWidget);
    });
  }
}
