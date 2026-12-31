import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

/// History's session rows with long names and big totals.
void main() {
  late AppDatabase db;
  late int exercise;
  late int plan;
  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    exercise = (await db.catalogue(category: ExerciseCategory.push)).first.id;
    plan = await db.createPlan('Push day', [exercise]);
  });
  tearDown(() => db.close());

  Future<void> pumpHistory(
    WidgetTester t, {
    required Size size,
    required double text,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  for (final (size, text) in [
    for (final s in phones)
      for (final x in textScales) (s, x),
    (const Size(320, 568), 2.0),
    (const Size(320, 568), 3.0),
  ]) {
    testWidgets('a long name and a big total stay in the rows at '
        '${size.width.toInt()}×${size.height.toInt()}, text $text', (t) async {
      final ids = <int>[];
      const name = '$longName and then some more';
      await t.runAsync(() async {
        final long = await db.createPlan(name, [exercise]);
        for (final day in [14, 15, 16]) {
          final at = DateTime(2026, 12, day, 9);
          final w = await db.startWorkout(day == 15 ? plan : long, at);
          await db.logSet(w, exercise, 9999, 10, at);
          await db.finishWorkout(w, at.add(const Duration(hours: 1)));
          ids.add(w);
        }
      });
      await pumpHistory(t, size: size, text: text);
      expect(t.takeException(), isNull);
      for (final (id, day) in [(ids[2], 'Wed 16'), (ids[0], 'Mon 14')]) {
        final row = find.byKey(Key('session-row-$id'));
        await t.scrollUntilVisible(
          row,
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        final bounds = t.getRect(row);
        final texts = find.descendant(of: row, matching: find.byType(RichText));
        for (final e in texts.evaluate()) {
          final r = t.getRect(find.byWidget(e.widget));
          expect(r.left, greaterThanOrEqualTo(bounds.left - 0.5));
          expect(r.right, lessThanOrEqualTo(bounds.right + 0.5));
          expect(r.top, greaterThanOrEqualTo(bounds.top - 0.5));
          expect(r.bottom, lessThanOrEqualTo(bounds.bottom + 0.5));
        }
        // The figures are whole: nothing limits or cuts their lines.
        final figures = t.widget<Text>(
          find.descendant(
            of: row,
            matching: find.text('99,990 kg · $day Dec · 60 min'),
          ),
        );
        expect(figures.maxLines, isNull);
        expect(figures.overflow, isNull);
        expect(t.takeException(), isNull);
      }
    });
  }
}
