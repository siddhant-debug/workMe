// The labels of the exercise chart, as drawn.
import 'package:drift/native.dart';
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
  final amount = RegExp(r' kg$');

  /// The chart's labels that match [pattern], left to right.
  List<({String text, Rect rect})> labels(WidgetTester t, [RegExp? pattern]) {
    final found = find.descendant(
      of: find.byKey(const Key('progress-chart')),
      matching: find.byWidgetPredicate(
        (w) => w is Text && (pattern ?? date).hasMatch(w.data ?? ''),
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

  /// Neither the dates nor the amounts run into each other or off the screen.
  void expectApart(WidgetTester t, double width, {String? reason}) {
    for (final pattern in [date, amount]) {
      final found = labels(t, pattern);
      for (var i = 0; i < found.length; i++) {
        expect(found[i].rect.left, greaterThanOrEqualTo(0), reason: reason);
        expect(
          found[i].rect.right,
          lessThanOrEqualTo(width + 0.5),
          reason: reason,
        );
        if (i > 0) {
          expect(
            found[i].rect.left,
            greaterThanOrEqualTo(found[i - 1].rect.right),
            reason: '${found[i - 1].text} and ${found[i].text} $reason',
          );
        }
      }
    }
  }

  String text(DateTime d) =>
      '${d.day} ${const {10: 'Oct', 11: 'Nov', 12: 'Dec'}[d.month]}';

  testWidgets('points sit on calendar days, whatever the time', (t) async {
    await log(t, [
      DateTime(2026, 10, 20, 23, 50),
      DateTime(2026, 11, 1, 0, 10),
      DateTime(2026, 12, 1, 22),
    ]);
    await pumpDetail(t);
    final x = [for (final l in labels(t)) l.rect.center.dx];
    expect((x[1] - x[0]) / (x[2] - x[0]), closeTo(12 / 42, 0.01));
  });

  testWidgets('each amount is centred over its date', (t) async {
    final at = [
      DateTime(2026, 10, 10, 9),
      DateTime(2026, 11, 3, 18),
      DateTime(2026, 12, 2, 7),
    ];
    await log(t, at);
    await pumpDetail(t);
    final dates = labels(t);
    final amounts = labels(t, amount);
    expect([for (final l in dates) l.text], at.map(text).toList());
    expect([for (final l in amounts) l.text], ['400 kg', '425 kg', '450 kg']);
    for (var i = 0; i < dates.length; i++) {
      expect(
        amounts[i].rect.center.dx,
        closeTo(dates[i].rect.center.dx, 1),
        reason: dates[i].text,
      );
    }
  });

  testWidgets('one session: one date in the middle', (t) async {
    await log(t, [DateTime(2026, 12, 4, 9)]);
    await pumpDetail(t);
    final found = labels(t);
    expect([for (final l in found) l.text], ['4 Dec']);
    expect(found.single.rect.center.dx, closeTo(195, 1));
  });

  testWidgets('two sessions on one day share one date', (t) async {
    await log(t, [
      DateTime(2026, 11, 2, 9),
      DateTime(2026, 12, 4, 8),
      DateTime(2026, 12, 4, 19),
    ]);
    await pumpDetail(t);
    expect([for (final l in labels(t)) l.text], ['2 Nov', '4 Dec']);
    // The later session of the day speaks for it.
    expect(labels(t, amount).last.text, '450 kg');
  });

  testWidgets('a long history still has its dates, after a range change', (
    t,
  ) async {
    // Every 5 days for most of a year.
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
    expectApart(t, 390);
  });

  for (final scale in [1.0, 1.4, 2.0]) {
    testWidgets('the date of a session today stays on a small phone at $scale', (
      t,
    ) async {
      await log(t, [
        DateTime(2026, 9, 30, 9),
        DateTime(2026, 11, 30, 9),
        now,
      ]);
      await pumpDetail(t, width: 320, text: scale);
      expect(labels(t).last.text, '16 Dec');
      expectApart(t, 320);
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
      for (final e in errors) {
        expect(e.exceptionAsString(), contains('overflowed'));
      }

      expect(labels(t).last.text, '16 Dec');
      expectApart(t, 320);
    });
  }

  // Every second day for two months, the last one two days ago.
  final crowded = [
    for (var i = 30; i >= 1; i--) DateTime(2026, 12, 16 - i * 2, 9),
  ];

  testWidgets('labels do not overlap with bold text', (t) async {
    await log(t, crowded);
    for (final width in [320.0, 375.0, 390.0, 440.0]) {
      await t.pumpWidget(const SizedBox());
      await pumpDetail(t, width: width, text: 1.4, bold: true);
      expectApart(t, width, reason: 'at $width');
    }
  });

  for (final size in phones) {
    for (final scale in textScalesOn(size)) {
      testWidgets('many sessions: labels do not overlap at '
          '${size.width.toInt()} wide, text $scale', (t) async {
        await log(t, crowded);
        await pumpDetail(t, width: size.width, text: scale);
        final found = labels(t);
        expect(found.length, greaterThanOrEqualTo(2));
        expect(found.last.text, text(crowded.last));
        expect(found.first.text, text(crowded.first));
        expectApart(t, size.width);
        expect(t.takeException(), isNull);
      });
    }
  }
}
