// The dates under the exercise chart, as drawn.
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/progress_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  late AppDatabase db;
  late Exercise bench;
  late int plan;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    bench = (await db.catalogue()).first;
    plan = await db.createPlan('Push', [bench.id]);
  });
  tearDown(() => db.close());

  Future<void> log(WidgetTester t, List<DateTime> at) => t.runAsync(() async {
    for (var i = 0; i < at.length; i++) {
      final w = await db.startWorkout(plan, at[i]);
      await db.logSet(w, bench.id, 40 + 2.5 * (i % 5), 10, at[i]);
    }
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  /// The exercise's own screen. Tall, so that everything is built.
  Future<void> pumpDetail(
    WidgetTester t, {
    double width = 390,
    double text = 1,
    bool bold = false,
  }) async {
    t.view.physicalSize = Size(width, 4000);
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
            ).copyWith(textScaler: TextScaler.linear(text), boldText: bold),
            child: child!,
          ),
          home: const Scaffold(body: ProgressView()),
        ),
      ),
    );
    await settle(t);
    await t.tap(find.byKey(Key('progress-row-${bench.id}')));
    await settle(t);
  }

  final date = RegExp(
    r'^\d{1,2} (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)$',
  );

  /// The dates under the chart, left to right.
  List<({String text, Rect rect})> labels(WidgetTester t) {
    final found = find.descendant(
      of: find.byKey(const Key('progress-chart')),
      matching: find.byWidgetPredicate(
        (w) => w is Text && date.hasMatch(w.data ?? ''),
      ),
    );
    return [
      for (var i = 0; i < found.evaluate().length; i++)
        (
          text: t.widget<Text>(found.at(i)).data!,
          rect: t.getRect(found.at(i)),
        ),
    ]..sort((a, b) => a.rect.left.compareTo(b.rect.left));
  }

  LineChartData chart(WidgetTester t) => t
      .widget<LineChart>(
        find.descendant(
          of: find.byKey(const Key('progress-chart')),
          matching: find.byType(LineChart),
        ),
      )
      .data;

  String text(DateTime d) =>
      '${d.day} ${const {10: 'Oct', 11: 'Nov', 12: 'Dec'}[d.month]}';

  /// Where the point at [x] is on the screen, from side to side.
  double pixel(WidgetTester t, double x, double textScale) {
    final data = chart(t);
    final rect = t.getRect(
      find.descendant(
        of: find.byKey(const Key('progress-chart')),
        matching: find.byType(LineChart),
      ),
    );
    final left = data.titlesData.leftTitles.sideTitles.reservedSize;
    return rect.left +
        left +
        (x - data.minX) / (data.maxX - data.minX) * (rect.width - left);
  }

  testWidgets('points sit on whole calendar days, whatever the time', (t) async {
    // 23:50 and 00:10 the next day are one day apart, not 20 minutes.
    await log(t, [
      DateTime(2026, 10, 20, 23, 50),
      DateTime(2026, 10, 21, 0, 10),
      DateTime(2026, 11, 1, 7),
      DateTime(2026, 12, 1, 22),
    ]);
    await pumpDetail(t);
    final xs = [for (final s in chart(t).lineBarsData[0].spots) s.x];
    for (final x in xs) {
      expect(x, x.roundToDouble());
    }
    expect([for (final x in xs) x - xs.first], [0, 1, 12, 42]);
  });

  testWidgets('the date axis steps one day at a time', (t) async {
    await log(t, [DateTime(2026, 11, 1, 9), DateTime(2026, 12, 1, 9)]);
    await pumpDetail(t);
    expect(chart(t).titlesData.bottomTitles.sideTitles.interval, 1);
  });

  testWidgets('dates are centred under their sessions, none for the target', (
    t,
  ) async {
    final at = [
      DateTime(2026, 10, 10, 9),
      DateTime(2026, 11, 3, 18),
      DateTime(2026, 12, 2, 7),
    ];
    await log(t, at);
    await pumpDetail(t);
    final found = labels(t);
    expect([for (final l in found) l.text], at.map(text).toList());
    final spots = chart(t).lineBarsData[0].spots;
    for (var i = 0; i < found.length; i++) {
      expect(
        found[i].rect.center.dx,
        closeTo(pixel(t, spots[i].x, 1), 1.5),
        reason: found[i].text,
      );
    }
  });

  testWidgets('one session: one date, centred under it', (t) async {
    await log(t, [DateTime(2026, 12, 4, 9)]);
    await pumpDetail(t);
    final found = labels(t);
    expect([for (final l in found) l.text], ['4 Dec']);
    expect(
      found.single.rect.center.dx,
      closeTo(pixel(t, chart(t).lineBarsData[0].spots.single.x, 1), 1.5),
    );
  });

  testWidgets('two sessions on one day share one date', (t) async {
    await log(t, [
      DateTime(2026, 11, 2, 9),
      DateTime(2026, 12, 4, 8),
      DateTime(2026, 12, 4, 19),
    ]);
    await pumpDetail(t);
    final spots = chart(t).lineBarsData[0].spots;
    expect(spots[1].x, spots[2].x);
    expect([for (final l in labels(t)) l.text], ['2 Nov', '4 Dec']);
  });

  testWidgets('a long history still has its dates, after a range change', (
    t,
  ) async {
    // Every 5 days for most of a year, so the axis starts far below 0.
    final at = [
      for (var i = 70; i >= 0; i--) DateTime(2026, 12, 16 - i * 5, 9),
    ];
    await log(t, at);
    await pumpDetail(t);
    await t.tap(find.text('1Y'));
    await settle(t);
    final found = labels(t);
    expect(found.length, greaterThanOrEqualTo(3));
    expect(found.last.text, '16 Dec');
    for (var i = 1; i < found.length; i++) {
      expect(found[i].rect.left, greaterThanOrEqualTo(found[i - 1].rect.right));
    }
  });

  // The last point is nearest the right edge when it is today and the range
  // is long. Its date must stay on the card, which is as wide as the screen.
  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('the date of a session today stays on a small phone at $scale', (
      t,
    ) async {
      await log(t, [DateTime(2026, 9, 30, 9), DateTime(2026, 11, 30, 9)]);
      await t.runAsync(() async {
        final w = await db.startWorkout(plan, now);
        await db.logSet(w, bench.id, 50, 10, now);
      });
      await pumpDetail(t, width: 320, text: scale);
      final last = labels(t).last;
      expect(last.text, '16 Dec');
      expect(last.rect.right, lessThanOrEqualTo(320));
    });
  }

  // The largest iOS text size. The screen's header already overflows there,
  // which is not about the chart, so layout overflows are set aside.
  for (final (name, days) in [
    ('far apart', [77, 16, 0]),
    ('one just before today', [77, 5, 3, 1, 0]),
    ('many close together', [for (var i = 30; i >= 0; i--) i * 2]),
  ]) {
    testWidgets('dates stay on screen and apart at text 3.1, $name', (t) async {
      await log(t, [for (final ago in days) DateTime(2026, 12, 16 - ago, 9)]);
      final errors = <FlutterErrorDetails>[];
      final report = FlutterError.onError;
      FlutterError.onError = errors.add;
      try {
        await pumpDetail(t, width: 320, text: 3.1);
      } finally {
        FlutterError.onError = report;
      }
      expect(errors.length, lessThanOrEqualTo(1));
      for (final e in errors) {
        expect(e.exceptionAsString(), contains('overflowed'));
      }

      final found = labels(t);
      expect(found.last.text, '16 Dec');
      for (var i = 0; i < found.length; i++) {
        expect(found[i].rect.left, greaterThanOrEqualTo(0));
        expect(found[i].rect.right, lessThanOrEqualTo(320.5));
        if (i > 0) {
          expect(
            found[i].rect.left,
            greaterThanOrEqualTo(found[i - 1].rect.right),
            reason: '${found[i - 1].text} and ${found[i].text}',
          );
        }
      }
    });
  }

  // Every second day for two months, the last one two days ago.
  final crowded = [
    for (var i = 30; i >= 1; i--) DateTime(2026, 12, 16 - i * 2, 9),
  ];

  testWidgets('dates do not overlap with bold text', (t) async {
    await log(t, crowded);
    for (final width in [320.0, 375.0, 390.0, 440.0]) {
      await t.pumpWidget(const SizedBox());
      await pumpDetail(t, width: width, text: 1.4, bold: true);
      final found = labels(t);
      for (var i = 1; i < found.length; i++) {
        expect(
          found[i].rect.left,
          greaterThanOrEqualTo(found[i - 1].rect.right),
          reason: '${found[i - 1].text} and ${found[i].text} at $width',
        );
      }
    }
  });

  for (final size in phones) {
    for (final scale in textScales) {
      testWidgets('many sessions: dates do not overlap at '
          '${size.width.toInt()} wide, text $scale', (t) async {
        await log(t, crowded);
        await pumpDetail(t, width: size.width, text: scale);
        final found = labels(t);
        expect(found.length, greaterThanOrEqualTo(2));
        expect(found.last.text, text(crowded.last));
        expect(found.first.text, text(crowded.first));
        final sessionDays = crowded.map(text).toSet();
        for (var i = 0; i < found.length; i++) {
          expect(sessionDays, contains(found[i].text));
          expect(found[i].rect.left, greaterThanOrEqualTo(0));
          expect(found[i].rect.right, lessThanOrEqualTo(size.width + 0.5));
          if (i > 0) {
            expect(
              found[i].rect.left,
              greaterThanOrEqualTo(found[i - 1].rect.right),
              reason: '${found[i - 1].text} and ${found[i].text}',
            );
          }
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
