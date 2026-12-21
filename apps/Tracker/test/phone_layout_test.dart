// New screens at the size of an iPhone 13 (390 x 844), also with large text.
// A layout overflow fails these tests.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/custom_exercise_screen.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Tools implements FileTools {
  @override
  Future<String> scratchFolder() async => Directory.systemTemp.path;

  @override
  Future<String> documentsFolder() async => Directory.systemTemp.path;

  @override
  Future<bool> share(String path) async => true;

  @override
  Future<String?> pickBackup() async => null;
}

void main() {
  late AppDatabase db;
  late int planId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    planId = await db.createPlan('Push', [
      all.firstWhere((e) => e.name == 'Barbell bench press').id,
      all.firstWhere((e) => e.name == 'Overhead cable triceps extension').id,
    ]);
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1, 9));
    await db.logSet(w, all.first.id, 60, 10, DateTime(2026, 12, 1, 9, 5));
  });
  tearDown(() => db.close());

  Future<void> pumpPhone(WidgetTester t, Widget home, double textScale) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 20, 12)),
          fileToolsProvider.overrideWithValue(_Tools()),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  for (final scale in [1.0, 1.4]) {
    group('text x$scale', () {
      testWidgets('Settings', (t) async {
        await pumpPhone(t, const SettingsScreen(), scale);
        expect(find.text('Back up now'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Today with the backup note and the gear', (t) async {
        await pumpPhone(
          t,
          Scaffold(body: TodayView(onStart: () {})),
          scale,
        );
        expect(find.byKey(const Key('backup-note')), findsOneWidget);
        expect(find.byKey(const Key('settings-button')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Workout screen with Same as last time', (t) async {
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        expect(find.byKey(const Key('same-as-last')), findsOneWidget);
        expect(find.byKey(const Key('exercise-menu')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Workout screen with the rest timer off', (t) async {
        await db.putSetting('restTimer', 'off');
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        expect(t.takeException(), isNull);
      });

      testWidgets('Swap sheet', (t) async {
        await pumpPhone(t, WorkoutScreen(planId: planId), scale);
        await t.tap(find.byKey(const Key('exercise-menu')));
        await t.pumpAndSettle();
        await t.tap(find.text('Swap exercise'));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pumpAndSettle();
        expect(find.byKey(const Key('swap-search')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Your own exercise form', (t) async {
        await pumpPhone(t, const CustomExerciseScreen(), scale);
        expect(find.byKey(const Key('custom-name')), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('Plan builder with a long plan and drag handles', (
        t,
      ) async {
        await pumpPhone(
          t,
          PlanBuilderScreen(editing: (await db.allDayPlans()).single),
          scale,
        );
        expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
        expect(t.takeException(), isNull);
      });
    });
  }
}
