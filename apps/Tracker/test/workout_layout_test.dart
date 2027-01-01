import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/ui/workout_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late int planId;

  setUpAll(loadAppFont);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    final id = await db.addCustomExercise(
      name: longName,
      category: ExerciseCategory.values.byName(all.first.category),
      equipment: 'Barbell',
      muscles: muscleInfo(all.first.name),
    );
    planId = await db.createPlan(longName, [id, all[1].id]);
    await db.setNote(id, 'Seat 4, left shoulder pinches near the bottom');
    final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
    for (var i = 0; i < 7; i++) {
      await db.logSet(w, id, 102.5, 12, DateTime(2026, 12, 1));
    }
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Size size, double text) async {
    await pumpOn(
      t,
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: WorkoutScreen(planId: planId),
      ),
      size: size,
      text: text,
    );
    await settle(t);
  }

  /// The whole row is between the header and the fixed bottom area.
  void expectRowShown(WidgetTester t, int number) {
    final row = t.getRect(find.byKey(Key('set-$number-row')));
    final list = t.getRect(find.byType(ListView));
    expect(row.top, greaterThanOrEqualTo(list.top - 0.5), reason: '$number');
    expect(row.bottom, lessThanOrEqualTo(list.bottom + 0.5), reason: '$number');
  }

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets(
        'a long name is whole on opening '
        '${size.width.toInt()}×${size.height.toInt()} at $text',
        (t) async {
          await pump(t, size, text);
          final list = t.getRect(find.byType(ListView));
          // The header shows the plan, which has the same name.
          final title = t.getRect(find.text(longName).last);
          expect(title.top, greaterThanOrEqualTo(list.top));
        },
      );

      testWidgets('fits ${size.width.toInt()}×${size.height.toInt()} at $text', (
        t,
      ) async {
        await pump(t, size, text);
        expect(t.takeException(), isNull);
        expect(find.byType(FilledButton), findsOneWidget);
        expectTapTarget(t, find.byKey(const Key('note-button')));
        expectTapTarget(t, find.byKey(const Key('exercise-menu')));
        expectTapTarget(t, find.byKey(const Key('finish-button')));
        // Last time had seven sets, so seven are asked for.
        for (var i = 1; i <= 7; i++) {
          expect(find.text('Set $i of 7'), findsOneWidget);
          await t.tap(find.textContaining(RegExp('^Log ')));
          await settle(t);
          // The next row. After the last set, that one, above the finished
          // panel.
          expectRowShown(t, i < 7 ? i + 1 : i);
        }
        expect(find.text('All 7 sets logged'), findsOneWidget);
        expectTapTarget(t, find.byKey(const Key('add-set')));
        expect(t.takeException(), isNull);
        // Editing adds Delete and Cancel.
        await t.ensureVisible(find.byKey(const Key('set-7-row')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('set-7-row')));
        await settle(t);
        expectRowShown(t, 7);
        expect(
          t.getRect(find.text('Cancel')).bottom,
          lessThanOrEqualTo(size.height),
        );
        expect(t.takeException(), isNull);
      });
    }
  }

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets(
        'editing set 1 keeps its row shown '
        '${size.width.toInt()}×${size.height.toInt()} at $text',
        (t) async {
          await pump(t, size, text);
          await t.tap(find.textContaining(RegExp('^Log ')));
          await settle(t);
          // Put the row at the very bottom, where Delete and Cancel appear.
          final row = find.byKey(const Key('set-1-row'));
          await Scrollable.ensureVisible(t.element(row), alignment: 1);
          await t.pumpAndSettle();
          await t.tap(row);
          await settle(t);
          expectRowShown(t, 1);
        },
      );
    }
  }

  testWidgets('390×844: the first set row shows without scrolling',(t) async {
    final all = await db.catalogue();
    planId = await db.createPlan('Push', [all.first.id]);
    await pump(t, const Size(390, 844), 1.0);
    expectRowShown(t, 1);
    final list = t.state<ScrollableState>(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(list.position.pixels, 0);
  });

  testWidgets('390×844 with safe areas: the same', (t) async {
    await pumpOn(
      t,
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: WorkoutScreen(planId: planId),
      ),
      padding: const EdgeInsets.only(top: 47, bottom: 34),
    );
    await settle(t);
    expectRowShown(t, 1);
    expect(t.takeException(), isNull);
  });
}
