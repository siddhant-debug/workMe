import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';

/// The real folders, but no share sheet or picker: they need a person.
class _RecordingTools extends DeviceFileTools {
  String? shared;
  String? pick;

  @override
  Future<bool> share(String path, {Rect? origin}) async {
    shared = path;
    return true;
  }

  @override
  Future<String?> pickBackup() async => pick;
}

/// Scrolls [f] into view and taps it. The wait afterwards is longer than the
/// app's double-tap guard, so the next tap counts.
Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
  await t.pump(const Duration(milliseconds: 900));
  await t.pumpAndSettle();
}

/// Opens a tab. While a list is scrolled the bar is one round button, which
/// brings the full bar back.
Future<void> goTab(WidgetTester t, String name) async {
  final circle = find.byKey(const Key('tab-circle-fade'));
  if (t.widget<AnimatedOpacity>(circle).opacity == 1) {
    await t.tap(circle);
    await t.pumpAndSettle();
  }
  await t.tap(find.text(name).last);
  await t.pumpAndSettle(const Duration(milliseconds: 500));
}

/// Taps through the real app on a simulator or phone. It uses the real
/// database, so run it on a simulator, not on the phone with your data.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('walk every tab, make a plan, log sets, finish', (t) async {
    await t.pumpWidget(const ProviderScope(child: TrackerApp()));
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) => tapOn(t, f);

    final plan = 'Test ${DateTime.now().millisecondsSinceEpoch % 100000}';

    // Workout tab: make a plan.
    await goTab(t, 'Workout');
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await t.enterText(find.byKey(const Key('planName')), plan);
    await tap(find.text('Barbell bench press'));
    await tap(find.text('Save plan'));
    expect(find.text(plan), findsWidgets);

    // Start it and log sets.
    await tap(find.byTooltip('Start $plan'));
    expect(find.text('Log set 1'), findsOneWidget);
    await tap(find.byTooltip('Weight up'));
    await tap(find.byTooltip('Reps down'));
    await tap(find.text('Log set 1'));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(find.text('Log set 2'));
    expect(find.text('Log set 3'), findsOneWidget);

    // Last exercise: the button says Finish.
    await tap(find.text('Finish'));
    await tap(find.byKey(const Key('finish-confirm')));

    // Progress: every range chip.
    await goTab(t, 'Progress');
    for (final r in ['1W', '1M', '3M', '6M', '1Y']) {
      await tap(find.text(r));
    }

    // A row opens the exercise's own screen.
    await tap(find.text('Barbell bench press'));

    // Weekly card: metrics, ranges and a bar, at real phone size.
    await t.scrollUntilVisible(
      find.byKey(const Key('weekly-card')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    for (final m in ['sets', 'sessions', 'volume']) {
      await tap(find.byKey(Key('metric-$m')));
    }
    await tap(find.byKey(const Key('weekly-bar-0')));
    for (final r in ['1W', '1M', '1Y', '3M']) {
      await t.scrollUntilVisible(
        find.text(r),
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.text(r));
    }
    await t.scrollUntilVisible(
      find.byKey(const Key('detail-back')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.byKey(const Key('detail-back')));

    // History: the session we just logged.
    await goTab(t, 'History');
    expect(find.textContaining('Barbell bench press'), findsWidgets);

    // Today.
    await goTab(t, 'Today');
  });

  testWidgets('edit a plan, edit and delete sets, two exercises, delete all', (
    t,
  ) async {
    await t.pumpWidget(const ProviderScope(child: TrackerApp()));
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) => tapOn(t, f);

    final id = DateTime.now().millisecondsSinceEpoch % 100000;
    final plan = 'Two $id';
    final renamed = 'Renamed $id';

    // Make a plan of two exercises.
    await goTab(t, 'Workout');
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await t.enterText(find.byKey(const Key('planName')), plan);
    await tap(find.text('Barbell bench press'));
    await t.dragUntilVisible(
      find.text('Pull-ups'),
      find.byType(ListView).first,
      const Offset(0, -300),
    );
    await t.pumpAndSettle();
    await tap(find.text('Pull-ups'));
    await tap(find.text('Save plan'));
    expect(find.text(plan), findsWidgets);

    // Rename it from the options menu.
    await tap(find.byTooltip('Options for $plan'));
    await tap(find.text('Edit'));
    expect(find.text('Edit plan'), findsOneWidget);
    await t.enterText(find.byKey(const Key('planName')), renamed);
    await tap(find.text('Save plan'));
    expect(find.text(renamed), findsWidgets);
    expect(find.text(plan), findsNothing);

    // Workout: log, edit, delete, log again.
    await tap(find.byTooltip('Start $renamed'));
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    await tap(find.text('Log set 1'));
    await tap(find.byKey(const Key('set-1-row')));
    expect(find.text('Update set 1'), findsOneWidget);
    await tap(find.byTooltip('Weight up'));
    await tap(find.text('Update set 1'));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(find.byKey(const Key('set-1-row')));
    await tap(find.text('Delete set 1'));
    expect(find.text('Log set 1'), findsOneWidget);
    await tap(find.text('Log set 1'));

    // Next exercise, log a bodyweight set, finish. Next and Finish are at the
    // end of the exercise's scrolling list, below the set table.
    Future<void> tapAtEnd(Finder f) async {
      for (var i = 0; i < 3; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -400));
        await t.pumpAndSettle();
      }
      await t.tap(f);
      await t.pumpAndSettle(const Duration(milliseconds: 500));
    }

    await tapAtEnd(find.text('Next: Pull-ups'));
    expect(find.text('Exercise 2 of 2'), findsOneWidget);
    await tap(find.text('Log set 1'));
    await tapAtEnd(find.text('Finish'));
    await tap(find.byKey(const Key('finish-confirm')));

    // History: delete the session.
    await goTab(t, 'History');
    expect(find.textContaining('Pull-ups'), findsWidgets);
    await tap(find.byTooltip('Options for $renamed session'));
    await tap(find.text('Delete session').last);
    await tap(find.text('Delete session').last);
    expect(find.byTooltip('Options for $renamed session'), findsNothing);

    // Delete the plan.
    await goTab(t, 'Workout');
    await tap(find.byTooltip('Options for $renamed'));
    await tap(find.text('Delete').last);
    await tap(find.text('Delete plan'));
    expect(find.text(renamed), findsNothing);
  });

  testWidgets('settings, own exercise, drag to reorder, swap in a workout', (
    t,
  ) async {
    await t.pumpWidget(const ProviderScope(child: TrackerApp()));
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) => tapOn(t, f);

    /// Scrolls until [f] is built, then a little more, so it is clear of the
    /// bar at the bottom of the screen.
    Future<void> scrollClear(Finder f) async {
      await t.scrollUntilVisible(
        f,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await t.pumpAndSettle();
    }

    final id = DateTime.now().millisecondsSinceEpoch % 100000;
    final own = 'Own lift $id';
    final plan = 'Mix $id';

    // Settings from Today: the switches work and Back returns.
    await tap(find.byKey(const Key('settings-button')));
    expect(find.text('Your data'), findsOneWidget);
    await tap(find.byKey(const Key('rest-switch')));
    await tap(find.byKey(const Key('rest-switch')));
    await tap(find.byTooltip('Back'));

    // A plan with the bench press and an exercise of our own.
    await goTab(t, 'Workout');
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await t.enterText(find.byKey(const Key('planName')), plan);
    await tap(find.text('Barbell bench press'));
    await t.scrollUntilVisible(
      find.byKey(const Key('add-own-exercise')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.byKey(const Key('add-own-exercise')));
    await t.enterText(find.byKey(const Key('custom-name')), own);
    await scrollClear(find.byKey(const Key('custom-main')));
    await tap(find.byKey(const Key('custom-main')));
    await scrollClear(find.byKey(const Key('custom-main-lats')));
    await tap(find.byKey(const Key('custom-main-lats')));
    await tap(find.byKey(const Key('custom-save')));

    // Drag the second row's handle above the first.
    await t.scrollUntilVisible(
      find.text('Your plan (2)'.toUpperCase()),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    final g = await t.startGesture(
      t.getCenter(find.byType(ReorderableDragStartListener).last),
    );
    await t.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, -14));
      await t.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await t.pumpAndSettle();
    await tap(find.text('Save plan'));

    // The first exercise of the workout is now our own one. Swap it.
    await tap(find.byTooltip('Start $plan'));
    expect(find.text(own), findsOneWidget);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
    await tap(find.byKey(const Key('exercise-menu')));
    await tap(find.text('Swap exercise'));
    await tap(find.byKey(const Key('swap-same-group')));
    await t.enterText(find.byKey(const Key('swap-search')), 'Pull-ups');
    await t.pumpAndSettle();
    // The search box holds the same words, so pick the list row.
    await tap(find.widgetWithText(ListTile, 'Pull-ups'));
    expect(find.text('Pull-ups'), findsOneWidget);
    expect(find.text(own), findsNothing);

    // Log a set, go on, finish.
    await tap(find.text('Log set 1'));
    await tap(find.text('Next: Barbell bench press'));
    await tap(find.text('Finish'));
    await tap(find.byKey(const Key('finish-confirm')));

    // Clean up: the session, the plan, then our exercise.
    await goTab(t, 'History');
    await tap(find.byTooltip('Options for $plan session'));
    await tap(find.text('Delete session').last);
    await tap(find.text('Delete session').last);
    await goTab(t, 'Workout');
    await tap(find.byTooltip('Options for $plan'));
    await tap(find.text('Delete').last);
    await tap(find.text('Delete plan'));
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await scrollClear(find.byTooltip('Delete $own'));
    await tap(find.byTooltip('Delete $own'));
    await tap(find.byKey(const Key('delete-own-confirm')));
    expect(find.text(own), findsNothing);
  });

  testWidgets('backup file from the real database, then restore it', (t) async {
    final tools = _RecordingTools();
    await t.pumpWidget(
      ProviderScope(
        overrides: [fileToolsProvider.overrideWithValue(tools)],
        child: const TrackerApp(),
      ),
    );
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) => tapOn(t, f);

    // Make something to find again: a plan.
    final plan = 'Backup ${DateTime.now().millisecondsSinceEpoch % 100000}';
    await goTab(t, 'Workout');
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await t.enterText(find.byKey(const Key('planName')), plan);
    await tap(find.text('Barbell bench press'));
    await tap(find.text('Save plan'));
    expect(find.text(plan), findsWidgets);

    // Back up: a real file with the plan in it.
    await goTab(t, 'Today');
    await tap(find.byKey(const Key('settings-button')));
    await tap(find.byKey(const Key('backup-now')));
    expect(find.text('Backed up'), findsOneWidget);
    expect(find.text('Today'), findsWidgets);
    final file = File(tools.shared!);
    expect(file.existsSync(), isTrue);
    expect(file.lengthSync(), greaterThan(10000));
    final copy = AppDatabase(NativeDatabase(file));
    expect((await copy.allDayPlans()).map((p) => p.name), contains(plan));
    await copy.close();

    // Restore that same file over the live database.
    tools.pick = file.path;
    await tap(find.byKey(const Key('restore')));
    await tap(find.byKey(const Key('restore-confirm')));
    expect(find.textContaining('Restored'), findsOneWidget);
    expect(
      File('${(await tools.documentsFolder())}/before-restore.sqlite')
          .existsSync(),
      isTrue,
    );
    await tap(find.byTooltip('Back'));
    await goTab(t, 'Workout');
    expect(find.byTooltip('Options for $plan'), findsOneWidget);

    // Clean up.
    await tap(find.byTooltip('Options for $plan'));
    await tap(find.text('Delete').last);
    await tap(find.text('Delete plan'));
    expect(find.text(plan), findsNothing);
  });

  testWidgets('finish early, continue from Today, add a set in History', (
    t,
  ) async {
    await t.pumpWidget(const ProviderScope(child: TrackerApp()));
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) => tapOn(t, f);

    final plan = 'Resume ${DateTime.now().millisecondsSinceEpoch % 100000}';
    await goTab(t, 'Workout');
    await t.scrollUntilVisible(find.text('New plan'), 200);
    await tap(find.text('New plan'));
    await t.enterText(find.byKey(const Key('planName')), plan);
    await tap(find.text('Barbell bench press'));
    await tap(find.text('Pull-ups'));
    await tap(find.text('Save plan'));

    // Log one set, then stop. Keep going first, then finish.
    await tap(find.byTooltip('Start $plan'));
    await tap(find.text('Log set 1'));
    await tap(find.byTooltip('Back'));
    expect(find.text('Finish workout?'), findsOneWidget);
    await tap(find.byKey(const Key('keep-going')));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(find.byTooltip('Back'));
    await tap(find.byKey(const Key('finish-confirm')));

    // Today offers to carry on; the set is still there.
    await goTab(t, 'Today');
    expect(find.text('Continue $plan'), findsOneWidget);
    expect(find.text('1 set logged today'), findsOneWidget);
    await tap(find.byKey(const Key('continue-workout')));
    expect(find.text('Log set 2'), findsOneWidget);
    await tap(find.text('Log set 2'));
    await tap(find.byTooltip('Back'));
    await tap(find.byKey(const Key('finish-confirm')));

    // One session, two sets.
    await goTab(t, 'Today');
    expect(find.text('2 sets logged today'), findsOneWidget);

    // History: add a set and an exercise to it.
    await goTab(t, 'History');
    await tap(find.byTooltip('Options for $plan session'));
    await tap(find.text('Edit session'));
    await tap(find.text('Add set').first);
    await tap(find.byKey(const Key('add-exercise')));
    await t.enterText(find.byKey(const Key('add-search')), 'Pull-ups');
    await t.pumpAndSettle();
    await tap(find.widgetWithText(ListTile, 'Pull-ups'));
    await tap(find.byTooltip('Back'));
    await goTab(t, 'Today');
    expect(find.text('4 sets logged today'), findsOneWidget);

    // Clean up.
    await goTab(t, 'History');
    await tap(find.byTooltip('Options for $plan session'));
    await tap(find.text('Delete session').last);
    await tap(find.text('Delete session').last);
    await goTab(t, 'Workout');
    await tap(find.byTooltip('Options for $plan'));
    await tap(find.text('Delete').last);
    await tap(find.text('Delete plan'));
    expect(find.text(plan), findsNothing);
  });
}
