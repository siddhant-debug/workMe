// The exercise screen: next target card, volume chart, past sessions.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/widgets/segments.dart';
import 'package:tracker/ui/widgets/sheen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late Exercise bench;
  late Exercise pullUps;
  late int plan;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    bench = all.firstWhere((e) => e.name == 'Barbell bench press');
    pullUps = all.firstWhere((e) => e.name == 'Pull-ups');
    plan = await db.createPlan('Push', [bench.id]);
  });
  tearDown(() => db.close());

  Future<void> log(DateTime at, int exercise, double kg, List<int> reps) async {
    final w = await db.startWorkout(plan, at);
    for (final r in reps) {
      await db.logSet(w, exercise, kg, r, at);
    }
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await t.pumpAndSettle();
  }

  /// Scrolls until [f] is in the middle of the screen, then taps it.
  Future<void> scrollAndTap(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        150,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(f);
    await settle(t);
  }

  Future<void> open(
    WidgetTester t,
    int exercise, {
    Size size = const Size(1200, 4000),
    double text = 1,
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
          home: const Scaffold(body: ProgressView()),
        ),
      ),
    );
    await settle(t);
    await scrollAndTap(t, find.byKey(Key('progress-row-$exercise')));
  }

  String text(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  Finder inChart(String s) => find.descendant(
    of: find.byKey(const Key('progress-chart')),
    matching: find.text(s),
  );

  testWidgets('the card shows the next target and the best set of all time', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 6, 4, 9), bench.id, 60, [8]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 35, [10, 9, 8]);
    });
    await open(t, bench.id);
    expect(find.text('Next target'), findsOneWidget);
    expect(find.text('Best 60×8'), findsOneWidget);
    expect(text(t, 'next-target'), '35 kg × 10');
    expect(
      find.text('Keep 35 kg and aim for 10 reps on every set.'),
      findsOneWidget,
    );
    expect(find.text('Step 2.5 kg'), findsOneWidget);
    expect(find.text('Chest, barbell'), findsOneWidget);
    // 1RM of 60×8 is 76.
    expect(find.text('1RM about 76 kg'), findsOneWidget);
  });

  testWidgets('volume per session, with the change since the first one', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench.id, 50, [10, 10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 50, [10, 10, 4]);
    });
    await open(t, bench.id);
    expect(find.text('Total volume, kg'), findsOneWidget);
    expect(inChart('1,000'), findsOneWidget);
    expect(inChart('1,200'), findsOneWidget);
    expect(inChart('4 Dec'), findsOneWidget);
    expect(inChart('11 Dec'), findsOneWidget);
    expect(text(t, 'volume-change'), '+20% since 4 Dec');
  });

  testWidgets('less volume reads as a drop', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench.id, 50, [10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 50, [8]);
    });
    await open(t, bench.id);
    expect(text(t, 'volume-change'), '−20% since 4 Dec');
    expect(
      t.widget<Text>(find.byKey(const Key('volume-change'))).style!.color,
      // The theme's red cannot be read on its card.
      Tokens.onHero,
    );
  });

  testWidgets('Smith keeps its capital in the header', (t) async {
    final row = (await t.runAsync(
      () => db.catalogue(),
    ))!.firstWhere((e) => e.name == 'Smith machine row');
    await t.runAsync(() => log(DateTime(2026, 12, 11, 9), row.id, 40, [8]));
    await open(t, row.id);
    expect(find.text('Back, Smith machine'), findsOneWidget);
  });

  testWidgets('an amount the line would cross moves under its point', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 1, 9), bench.id, 50, [2]);
      await log(DateTime(2026, 12, 2, 9), bench.id, 50, [10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 50, [10, 1]);
    });
    await open(t, bench.id, size: const Size(390, 2000));
    final top = t.getRect(find.byKey(const Key('progress-chart'))).top;
    // The line leaves the first point steeply upwards.
    expect(t.getRect(inChart('100')).top - top, greaterThan(100));
    // Nothing crosses above the highest point.
    expect(t.getRect(inChart('550')).top - top, lessThan(10));
  });

  testWidgets('the same volume, and none at all', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench.id, 50, [10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 50, [10]);
    });
    await open(t, bench.id);
    expect(text(t, 'volume-change'), 'Same as 4 Dec');
  });

  testWidgets('no percentage from a session of 0 kg', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench.id, 0, [10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 50, [10]);
    });
    await open(t, bench.id);
    expect(inChart('0'), findsOneWidget);
    expect(find.byKey(const Key('volume-change')), findsNothing);
  });

  testWidgets('one session: one point and no percentage', (t) async {
    await t.runAsync(() => log(DateTime(2026, 12, 11, 9), bench.id, 50, [8]));
    await open(t, bench.id);
    expect(inChart('400'), findsOneWidget);
    expect(find.byKey(const Key('volume-change')), findsNothing);
  });

  testWidgets('nothing in the range: the card and past sessions stay', (
    t,
  ) async {
    await t.runAsync(() => log(DateTime(2026, 12, 2, 9), bench.id, 50, [8]));
    await open(t, bench.id);
    await scrollAndTap(t, find.text('1W'));
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byKey(const Key('progress-chart')), findsNothing);
    expect(find.byKey(const Key('next-target')), findsOneWidget);
    expect(find.text('Past sessions'), findsOneWidget);
    expect(find.text('50×8'), findsOneWidget);
    expect(find.text('400 kg'), findsOneWidget);
  });

  testWidgets('bodyweight counts reps and has no 1RM', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), pullUps.id, 0, [8, 7]);
      await log(DateTime(2026, 12, 11, 9), pullUps.id, 10, [6]);
    });
    await open(t, pullUps.id);
    expect(find.text('Total reps'), findsOneWidget);
    expect(find.text('Total volume, kg'), findsNothing);
    expect(inChart('15'), findsOneWidget);
    expect(inChart('6'), findsOneWidget);
    expect(find.textContaining('1RM'), findsNothing);
    expect(find.text('Best +10×6'), findsOneWidget);
    expect(find.text('BW×8'), findsOneWidget);
  });

  testWidgets('the cards and the range pills are glassy', (t) async {
    await t.runAsync(() => log(DateTime(2026, 12, 11, 9), bench.id, 50, [8]));
    await open(t, bench.id);
    expect(
      t.widget<Sheen>(find.byKey(const Key('next-card'))).color,
      Tokens.accent,
    );
    expect(
      t.widget<Sheen>(find.byKey(const Key('volume-card'))).color,
      Tokens.hero,
    );
    expect(
      find.descendant(
        of: find.byType(Segments<String>),
        matching: find.byType(Sheen),
      ),
      findsNWidgets(5),
    );
  });

  for (final size in phones) {
    for (final scale in textScalesOn(size)) {
      testWidgets('long name and values fit '
          '${size.width.toInt()}×${size.height.toInt()} at $scale', (t) async {
        late int id;
        await t.runAsync(() async {
          id = await db.addCustomExercise(
            name: longName,
            category: ExerciseCategory.push,
            equipment: 'Dumbbell',
            muscles: (primary: [Muscle.upperChest], secondary: []),
          );
          await log(DateTime(2026, 12, 8, 9), id, 102.5, [12, 12, 12]);
          await log(DateTime(2026, 12, 15, 9), id, 112.5, [12, 12, 12, 12, 12]);
        });
        await open(t, id, size: size, text: scale);
        expect(t.takeException(), isNull);
        expectInside(t, find.byKey(const Key('detail-title')), size);
        expectInside(t, find.byKey(const Key('next-target')), size);
        expectTapTarget(t, find.byKey(const Key('detail-back')));

        final list = find.byType(Scrollable).first;
        for (final f in [
          find.text('Total volume, kg'),
          find.byKey(const Key('volume-change')),
          find.text('1Y'),
          find.text('Past sessions'),
          find.text('Tue 8 Dec'),
        ]) {
          await t.scrollUntilVisible(f, 100, scrollable: list);
          expect(t.takeException(), isNull);
          expectInside(t, f, size);
        }
      });
    }
  }
}
