import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

/// The workout rows on History's week cards.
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

  /// One set of 40 kg × 10, so 400 kg.
  Future<int> session(DateTime at, {int? planId, double kg = 40}) async {
    final w = await db.startWorkout(planId ?? plan, at);
    await db.logSet(w, exercise, kg, 10, at);
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpHistory(
    WidgetTester t, {
    Size size = const Size(390, 8000),
    double text = 1,
    EdgeInsets padding = EdgeInsets.zero,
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
            ).copyWith(textScaler: TextScaler.linear(text), padding: padding),
            child: child!,
          ),
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await settle(t);
  }

  Finder key(String k) => find.byKey(Key(k));
  Finder row(int id) => key('week-row-$id');
  Finder inRow(int id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  final anyRow = find.byWidgetPredicate((w) {
    final k = w.key;
    return k is ValueKey<String> && k.value.startsWith('week-row-');
  });
  final boxes = key('week-rows-scroll');
  String total(WidgetTester t) => t.widget<Text>(key('week-total')).data!;

  testWidgets('an empty week has no rows of its own, past cards do', (t) async {
    final ids = <int>[];
    await t.runAsync(() async {
      for (final day in [7, 8, 9]) {
        ids.add(await session(DateTime(2026, 12, day, 9)));
      }
    });
    await pumpHistory(t);
    expect(key('week-none'), findsOneWidget);
    expect(key('week-total'), findsNothing);
    expect(anyRow, findsNWidgets(3));
    // Three in a past week scroll like in this one.
    expect(boxes, findsOneWidget);
    expect(
      t.getTopLeft(row(ids.last)).dy,
      greaterThan(t.getBottomLeft(find.text('Last week')).dy),
    );
  });

  testWidgets('one workout is one row and no box', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9));
    });
    await pumpHistory(t);
    expect(anyRow, findsOneWidget);
    expect(inRow(id, 'Push day'), findsOneWidget);
    expect(inRow(id, 'Wed'), findsOneWidget);
    expect(inRow(id, '400 kg'), findsOneWidget);
    expect(boxes, findsNothing);
  });

  testWidgets('five workouts take the room of three, the last is reached by '
      'scrolling', (t) async {
    final ids = <int>[];
    await t.runAsync(() async {
      for (final day in [14, 15, 16]) {
        ids.add(await session(DateTime(2026, 12, day, 9)));
      }
    });
    await pumpHistory(t);
    final three = t.getSize(boxes).height;
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() async {
      ids.add(await session(DateTime(2026, 12, 16, 11)));
      ids.add(await session(DateTime(2026, 12, 16, 13)));
    });
    await pumpHistory(t);
    expect(anyRow, findsNWidgets(5));
    expect(t.getSize(boxes).height, three);
    expect(three, t.getSize(row(ids[0])).height * 2.5);
    await t.drag(boxes, const Offset(0, -1000));
    await t.pumpAndSettle();
    // The oldest, Monday's, now sits at the bottom of the box.
    expect(
      t.getRect(row(ids[0])).bottom,
      moreOrLessEquals(t.getRect(boxes).bottom, epsilon: 0.5),
    );
  });

  testWidgets('the notch and home bar do not shorten the scrollbar', (t) async {
    await t.runAsync(() async {
      for (final day in [14, 15, 16]) {
        await session(DateTime(2026, 12, day, 9));
      }
    });
    await pumpHistory(t, padding: const EdgeInsets.only(top: 47, bottom: 34));
    final height = t.getSize(boxes).height;
    // Two and a half of three rows show, so the thumb is that much of the box.
    expect(
      find.descendant(of: boxes, matching: find.byType(RawScrollbar)),
      paints..something((method, args) {
        if (method != #drawRRect) return false;
        final thumb = args.first as RRect;
        return thumb.top.abs() < 0.5 &&
            (thumb.height - height * 2.5 / 3).abs() < 0.5;
      }),
    );
  });

  testWidgets('deleting down to two takes the box away', (t) async {
    await t.runAsync(() async {
      for (final day in [14, 15, 16]) {
        await session(DateTime(2026, 12, day, 9));
      }
    });
    await pumpHistory(t);
    expect(boxes, findsOneWidget);
    await t.tap(find.byTooltip('Options for Push day session').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(TextButton, 'Delete session'));
    await settle(t);
    expect(anyRow, findsNWidgets(2));
    expect(boxes, findsNothing);
  });

  testWidgets('a week starts Monday at midnight', (t) async {
    late int sunday;
    late int monday;
    await t.runAsync(() async {
      sunday = await session(DateTime(2026, 12, 13, 23, 59), kg: 30);
      monday = await session(DateTime(2026, 12, 14));
    });
    await pumpHistory(t);
    expect(total(t), '400');
    expect(inRow(monday, 'Mon'), findsOneWidget);
    expect(inRow(sunday, 'Sun'), findsOneWidget);
    final heading = t.getTopLeft(find.text('Last week')).dy;
    expect(t.getTopLeft(row(monday)).dy, lessThan(heading));
    expect(t.getTopLeft(row(sunday)).dy, greaterThan(heading));
  });

  testWidgets('with one plan there is no tab row and the rows show', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9));
    });
    await pumpHistory(t);
    expect(key('plan-tab-0'), findsNothing);
    expect(row(id), findsOneWidget);
  });

  testWidgets('a plan tab has no rows on any week, Weekly brings them back', (
    t,
  ) async {
    await t.runAsync(() async {
      final pull = await db.createPlan('Pull day', [exercise]);
      for (final day in [7, 8, 9, 14, 15, 16]) {
        await session(DateTime(2026, 12, day, 9));
      }
      await session(DateTime(2026, 12, 16, 11), planId: pull);
    });
    await pumpHistory(t);
    expect(anyRow, findsNWidgets(7));
    expect(boxes, findsNWidgets(2));
    await t.tap(key('plan-tab-1'));
    await t.pumpAndSettle();
    expect(anyRow, findsNothing);
    expect(boxes, findsNothing);
    expect(total(t), '1,200');
    await t.tap(key('plan-tab-0'));
    await t.pumpAndSettle();
    expect(anyRow, findsNWidgets(7));
  });

  for (final (size, text) in [
    for (final s in phones)
      for (final x in textScales) (s, x),
    (const Size(320, 568), 2.0),
    (const Size(320, 568), 3.0),
  ]) {
    testWidgets('a long name and a big total stay in the rows at '
        '${size.width.toInt()}×${size.height.toInt()}, text $text', (t) async {
      final ids = <int>[];
      await t.runAsync(() async {
        final long = await db.createPlan('$longName and then some more', [
          exercise,
        ]);
        for (final day in [14, 15, 16]) {
          ids.add(
            await session(
              DateTime(2026, 12, day, 9),
              planId: day == 15 ? plan : long,
              kg: 9999,
            ),
          );
        }
      });
      await pumpHistory(t, size: size, text: text);
      expect(t.takeException(), isNull);
      final box = t.getRect(boxes);
      final height = t.getSize(row(ids[2])).height;
      expect(box.height, moreOrLessEquals(height * 2.5, epsilon: 0.01));
      for (final id in ids) {
        expect(t.getSize(row(id)).height, height);
        final bounds = t.getRect(row(id));
        final texts = find.descendant(of: row(id), matching: find.byType(Text));
        expect(texts, findsNWidgets(3));
        for (var i = 0; i < 3; i++) {
          final r = t.getRect(texts.at(i));
          expect(r.left, greaterThanOrEqualTo(bounds.left - 0.5));
          expect(r.right, lessThanOrEqualTo(bounds.right + 0.5));
          expect(r.top, greaterThanOrEqualTo(bounds.top - 0.5));
          expect(r.bottom, lessThanOrEqualTo(bounds.bottom + 0.5));
        }
      }
      // The long name is one cut line; the figures are whole.
      final name = t.renderObject<RenderParagraph>(
        find.descendant(
          of: row(ids[2]),
          matching: find.text('$longName and then some more'),
        ),
      );
      expect(name.didExceedMaxLines, isTrue);
      final kg = t.renderObject<RenderParagraph>(inRow(ids[2], '99,990 kg'));
      expect(
        kg.size.width,
        greaterThanOrEqualTo(kg.getMaxIntrinsicWidth(double.infinity) - 0.5),
      );
    });
  }
}
