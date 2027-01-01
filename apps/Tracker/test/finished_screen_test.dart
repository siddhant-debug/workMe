import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/workout_summary.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/finished_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

class _Tools implements FileTools {
  _Tools(this.dir);
  final Directory dir;
  bool broken = false;
  @override
  Future<String> scratchFolder() async => dir.path;
  @override
  Future<String> documentsFolder() async =>
      broken ? throw const FileSystemException('full') : dir.path;
  @override
  Future<bool> share(String path, {Rect? origin}) async => true;
  @override
  Future<String?> pickBackup() async => null;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late _Tools tools;
  late Exercise ex;
  late int planId;

  setUpAll(loadAppFont);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_finished_');
    tools = _Tools(dir);
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).first;
    planId = await db.createPlan('Push', [ex.id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  var now = DateTime(2026, 12, 21, 19);
  setUp(() => now = DateTime(2026, 12, 21, 19));

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          fileToolsProvider.overrideWithValue(tools),
          timersEnabledProvider.overrideWithValue(false),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  Future<void> previous(int reps) async {
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
    for (var i = 0; i < 3; i++) {
      await db.logSet(w, ex.id, 40, reps, DateTime(2026, 12, 1));
    }
  }

  Future<void> finish(WidgetTester t) async {
    await t.tap(find.byKey(const Key('finish-button')));
    await settle(t);
    await t.tap(find.byKey(const Key('finish-confirm')));
    await settle(t);
  }

  Future<void> logAndFinish(WidgetTester t) async {
    await t.tap(find.textContaining(RegExp('^Log ')));
    await settle(t);
    await finish(t);
  }

  String hero(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('finished-hero'))).data!;

  testWidgets('normal: the targets beaten and what improved', (t) async {
    await t.runAsync(() => previous(9));
    await pump(t, WorkoutScreen(planId: planId));
    await logAndFinish(t); // the target, 40 × 10

    expect(find.byType(WorkoutScreen), findsNothing);
    expect(hero(t), '1 of 1');
    expect(find.text('Targets beaten'), findsOneWidget);
    expect(find.text('1 exercise finished.'), findsOneWidget);
    expect(find.text('What you beat'), findsOneWidget);
    expect(find.text('40×9 → 40×10'), findsOneWidget);
    expect(find.text('+1 rep'), findsOneWidget);
    expect(find.text('New baseline'), findsNothing);
  });

  testWidgets('nothing to beat', (t) async {
    // 40 × 10, 10, 8: the target repeats the best set.
    await t.runAsync(() async {
      final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
      for (final r in [10, 10, 8]) {
        await db.logSet(w, ex.id, 40, r, DateTime(2026, 12, 1));
      }
    });
    await pump(t, WorkoutScreen(planId: planId));
    await logAndFinish(t);

    expect(hero(t), 'Done');
    expect(find.text('Targets beaten'), findsNothing);
    expect(find.text('1 exercise finished.'), findsOneWidget);
    expect(find.text('What you beat'), findsNothing);
    expect(find.text('New baseline'), findsNothing);
  });

  testWidgets('nothing beaten', (t) async {
    await t.runAsync(() => previous(9));
    await pump(t, WorkoutScreen(planId: planId));
    await t.tap(find.byTooltip('Reps down'));
    await logAndFinish(t);

    expect(hero(t), 'Done');
    expect(
      find.text('0 of 1 targets beaten. 1 exercise finished.'),
      findsOneWidget,
    );
    expect(find.text('What you beat'), findsNothing);
  });

  testWidgets('only baselines, with BW for bodyweight', (t) async {
    final pull = (await db.catalogue()).firstWhere((e) => e.name == 'Pull-ups');
    final id = await db.createPlan('Pull', [pull.id]);
    await pump(t, WorkoutScreen(planId: id));
    await logAndFinish(t);

    expect(hero(t), 'Done');
    expect(
      find.text('1 exercise finished, 1 new baseline set.'),
      findsOneWidget,
    );
    expect(find.text('What you beat'), findsNothing);
    expect(find.text('New baseline'), findsOneWidget);
    expect(find.text('BW×8'), findsOneWidget);
  });

  testWidgets('a continued session counts the earlier sets too', (t) async {
    await t.runAsync(() => previous(9));
    late int today;
    await t.runAsync(() async {
      today = await db.startWorkout(planId, DateTime(2026, 12, 21, 9));
      await db.logSet(today, ex.id, 40, 10, DateTime(2026, 12, 21, 9));
    });
    await pump(t, WorkoutScreen(planId: planId, resumeWorkoutId: today));
    await finish(t); // nothing new logged

    expect(hero(t), '1 of 1');
    expect(find.text('40×9 → 40×10'), findsOneWidget);
  });

  testWidgets('a failed copy does not block finishing', (t) async {
    tools.broken = true;
    await pump(t, WorkoutScreen(planId: planId));
    await logAndFinish(t);

    expect(find.byType(FinishedScreen), findsOneWidget);
    final w = (await t.runAsync(() => db.select(db.workouts).get()))!.single;
    expect(w.endedAt, isNotNull);
  });

  testWidgets('Done goes back to Today, which shows the new session', (
    t,
  ) async {
    // A new session is stamped with the real time, so Today reads it too.
    now = DateTime.now();
    await pump(t, Scaffold(body: TodayView(onStart: () {})));
    expect(find.byKey(const Key('today-first')), findsOneWidget);
    expect(find.byKey(const Key('continue-workout')), findsNothing);
    await t.tap(find.byKey(const Key('start-workout')));
    await settle(t);
    await logAndFinish(t);
    await t.tap(find.byKey(const Key('finished-done')));
    await settle(t);

    expect(find.byType(FinishedScreen), findsNothing);
    expect(find.byType(WorkoutScreen), findsNothing);
    expect(find.bySemanticsLabel('1 of 5 workouts this week'), findsOneWidget);
    expect(find.text('Done today'), findsOneWidget);
    final card = find.byKey(const Key('today-card'));
    for (final words in ['1', 'set']) {
      expect(
        find.descendant(of: card, matching: find.text(words)),
        findsOneWidget,
      );
    }
    expect(find.byKey(const Key('continue-workout')), findsNothing);
  });

  group('layout', () {
    SetLog s(double kg, int reps) => SetLog(kg, reps);
    ExerciseWork work(int i) => (
      name: '$longName $i',
      last: [for (var k = 0; k < 7; k++) s(102.5, 11)],
      target: const Target(102.5, 12),
      done: [for (var k = 0; k < 7; k++) s(102.5, 12)],
    );
    final summary = summariseWorkout([
      for (var i = 0; i < 12; i++) work(i),
      (name: longName, last: [], target: null, done: [s(102.5, 12)]),
    ]);

    for (final size in phones) {
      for (final text in textScalesOn(size)) {
        testWidgets('fits ${size.width.toInt()}×${size.height.toInt()} '
            'at $text', (t) async {
          await pumpOn(
            t,
            FinishedScreen(planName: longName, summary: summary),
            size: size,
            text: text,
          );
          expect(t.takeException(), isNull);
          await t.scrollUntilVisible(
            find.text('New baseline'),
            200,
            scrollable: find.byType(Scrollable),
          );
          await t.drag(find.byType(ListView), const Offset(0, -600));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        });
      }
    }
  });
}
