import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/screen_awake.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Awake implements ScreenAwake {
  final calls = <bool>[];
  @override
  Future<void> set(bool on) async => calls.add(on);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Exercise barbell;
  late Exercise cable;
  late Exercise machine;
  late Exercise dumbbell;
  late int planId;
  late _Awake awake;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    barbell = all.firstWhere((e) => e.name == 'Barbell bench press');
    cable = all.firstWhere((e) => e.equipment == 'Cable');
    machine = all.firstWhere((e) => e.equipment == 'Machine');
    dumbbell = all.firstWhere((e) => e.equipment == 'Dumbbell');
    planId = await db.createPlan('Mix', [
      cable.id,
      machine.id,
      dumbbell.id,
      barbell.id,
    ]);
    awake = _Awake();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, {Widget? home}) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          screenAwakeProvider.overrideWithValue(awake),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: home ?? WorkoutScreen(planId: planId),
        ),
      ),
    );
    await settle(t);
  }

  String weight(WidgetTester t) =>
      t.widget<Text>(find.byKey(const Key('weight-value'))).data!;

  group('weight step', () {
    test('by equipment', () {
      expect(stepForEquipment('Cable'), 5);
      expect(stepForEquipment('Machine'), 5);
      expect(stepForEquipment('Dumbbell'), 2.5);
      expect(stepForEquipment('Barbell'), 2.5);
      expect(stepForEquipment('Bodyweight'), 2.5);
    });

    test('the overload rule steps by the given amount', () {
      const sets = [SetLog(40, 10), SetLog(40, 10), SetLog(40, 10)];
      expect(nextTarget(sets)!.weightKg, 42.5);
      expect(nextTarget(sets, step: 5)!.weightKg, 45);
      expect(nextTarget(sets, step: 5)!.reps, minReps);
    });

    testWidgets('cable and machine buttons move 5, others 2.5', (t) async {
      await t.runAsync(() async {
        // Last time 3 x 10 at 40 on every exercise.
        final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
        for (final e in [cable, machine, dumbbell, barbell]) {
          for (var i = 0; i < 3; i++) {
            await db.logSet(w, e.id, 40, 10, DateTime(2026, 12, 1));
          }
        }
      });
      await pump(t);
      // Cable: target 45, and one tap up is 50.
      expect(weight(t), '45');
      await t.tap(find.byTooltip('Weight up'));
      await t.pump();
      expect(weight(t), '50');
      await t.tap(find.byTooltip('Weight down'));
      await t.tap(find.byTooltip('Weight down'));
      await t.pump();
      expect(weight(t), '40');

      await t.tap(find.text('Next: ${machine.name}'));
      await settle(t);
      expect(weight(t), '45');

      await t.tap(find.text('Next: ${dumbbell.name}'));
      await settle(t);
      expect(weight(t), '42.5');
      await t.tap(find.byTooltip('Weight up'));
      await t.pump();
      expect(weight(t), '45');
    });
  });

  group('notes', () {
    test('save, change and clear', () async {
      expect(await db.noteOf(cable.id), '');
      await db.setNote(cable.id, ' seat 4 ');
      expect(await db.noteOf(cable.id), 'seat 4');
      await db.setNote(cable.id, 'seat 5');
      expect(await db.noteOf(cable.id), 'seat 5');
      await db.setNote(cable.id, '  ');
      expect(await db.noteOf(cable.id), '');
    });

    test('a backup carries the notes', () async {
      await db.setNote(cable.id, 'seat 4');
      final dir = Directory.systemTemp.createTempSync('tracker_notes_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = '${dir.path}/b.sqlite';
      await db.exportTo(file);
      await db.setNote(cable.id, '');
      await db.restoreFrom(file);
      expect(await db.noteOf(cable.id), 'seat 4');
    });

    testWidgets('add a note, see it again next time', (t) async {
      await pump(t);
      expect(find.byTooltip('Add note'), findsOneWidget);
      await t.tap(find.byKey(const Key('note-button')));
      await settle(t);
      await t.enterText(find.byKey(const Key('note-field')), 'seat 4');
      await t.tap(find.byKey(const Key('note-save')));
      await settle(t);
      expect(find.text('seat 4'), findsOneWidget);
      expect(await t.runAsync(() => db.noteOf(cable.id)), 'seat 4');

      // A new workout shows it from the start.
      await pump(t, home: const SizedBox());
      await pump(t);
      expect(find.text('seat 4'), findsOneWidget);
    });

    testWidgets('clearing the text removes the note', (t) async {
      await t.runAsync(() => db.setNote(cable.id, 'seat 4'));
      await pump(t);
      await t.tap(find.byKey(const Key('note-button')));
      await settle(t);
      await t.enterText(find.byKey(const Key('note-field')), '');
      await t.tap(find.byKey(const Key('note-save')));
      await settle(t);
      expect(find.byTooltip('Add note'), findsOneWidget);
      expect(await t.runAsync(() => db.noteOf(cable.id)), '');
    });
  });

  group('keep screen on', () {
    testWidgets('off by default: the screen is not touched on open', (t) async {
      await pump(t);
      expect(awake.calls.where((c) => c), isEmpty);
    });

    testWidgets('on: awake while open, released when it closes', (t) async {
      await t.runAsync(() => db.putSetting('keepAwake', 'on'));
      await pump(t);
      expect(awake.calls, [true]);
      await pump(t, home: const SizedBox());
      expect(awake.calls, [true, false]);
    });
  });
}
