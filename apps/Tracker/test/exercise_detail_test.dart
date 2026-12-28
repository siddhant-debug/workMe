// The redesigned exercise screen: hero, weekly card and its layout.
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

  Future<void> log(
    DateTime at,
    int exercise,
    double kg,
    List<int> reps,
  ) async {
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

  testWidgets('the hero names the day of the best set and the change', (
    t,
  ) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), bench.id, 30, [10]);
      await log(DateTime(2026, 12, 11, 9), bench.id, 35, [10]);
    });
    await open(t, bench.id);
    expect(find.text('Best set, 11 Dec'), findsOneWidget);
    expect(find.text('+5 kg'), findsOneWidget);
    expect(text(t, 'best-set'), '35 kg × 10');
    expect(find.text('step 2.5 kg'), findsOneWidget);
  });

  testWidgets('one session: no change in the hero', (t) async {
    await t.runAsync(() => log(DateTime(2026, 12, 11, 9), bench.id, 50, [8]));
    await open(t, bench.id);
    expect(find.text('Best set, 11 Dec'), findsOneWidget);
    expect(find.text('same'), findsNothing);
    expect(find.byKey(const Key('one-session-hint')), findsOneWidget);
  });

  testWidgets('nothing in the range: no hero, past sessions stay', (t) async {
    await t.runAsync(() => log(DateTime(2026, 12, 2, 9), bench.id, 50, [8]));
    await open(t, bench.id);
    await scrollAndTap(t, find.text('1W'));
    expect(find.text('No sessions in this range.'), findsOneWidget);
    expect(find.byKey(const Key('best-set')), findsNothing);
    expect(find.byKey(const Key('weekly-card')), findsNothing);
    expect(find.text('Past sessions'), findsOneWidget);
    expect(find.text('50×8'), findsOneWidget);
  });

  testWidgets('bodyweight reads BW and +10, with no 1RM', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 4, 9), pullUps.id, 0, [8]);
      await log(DateTime(2026, 12, 11, 9), pullUps.id, 10, [6]);
    });
    await open(t, pullUps.id);
    expect(text(t, 'best-set'), '+10 kg × 6');
    expect(find.text('BW×8'), findsOneWidget);
    expect(find.text('+10×6'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('1W: the total, a day, the total again', (t) async {
    await t.runAsync(() async {
      await log(DateTime(2026, 12, 14, 9), bench.id, 50, [10]);
      await log(DateTime(2026, 12, 15, 9), bench.id, 50, [8]);
    });
    await open(t, bench.id);
    await scrollAndTap(t, find.text('1W'));
    expect(text(t, 'weekly-readout'), '900 kg');
    expect(text(t, 'weekly-when'), 'This week, 2 sessions');
    await scrollAndTap(t, find.byKey(const Key('weekly-bar-0')));
    expect(text(t, 'weekly-readout'), '500 kg');
    expect(text(t, 'weekly-when'), 'Mon 14 Dec');
    await scrollAndTap(t, find.byKey(const Key('weekly-bar-1')));
    expect(text(t, 'weekly-readout'), '400 kg');
    await scrollAndTap(t, find.byKey(const Key('weekly-bar-1')));
    expect(text(t, 'weekly-readout'), '900 kg');
    expect(text(t, 'weekly-when'), 'This week, 2 sessions');
  });

  testWidgets('other ranges keep the chosen week on a second tap', (t) async {
    await t.runAsync(() => log(DateTime(2026, 12, 8, 9), bench.id, 50, [10]));
    await open(t, bench.id);
    await scrollAndTap(t, find.byKey(const Key('weekly-bar-11')));
    await scrollAndTap(t, find.byKey(const Key('weekly-bar-11')));
    expect(text(t, 'weekly-when'), 'Week of 7 Dec');
  });

  for (final size in phones) {
    for (final scale in textScales) {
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
        expectInside(t, find.byKey(const Key('best-set')), size);
        expectTapTarget(t, find.byKey(const Key('detail-back')));

        final list = find.byType(Scrollable).first;
        for (final f in [
          find.text('Next target'),
          find.text('Estimated 1RM'),
          find.byKey(const Key('metric-sessions')),
          find.byKey(const Key('weekly-summary')),
          find.text('Tue 8 Dec'),
        ]) {
          await t.scrollUntilVisible(f, 100, scrollable: list);
          expect(t.takeException(), isNull);
          expectInside(t, f, size);
        }
        await t.scrollUntilVisible(
          find.byKey(const Key('metric-sets')),
          -100,
          scrollable: list,
        );
        expectTapTarget(t, find.byKey(const Key('metric-sets')));
        await scrollAndTap(t, find.byKey(const Key('metric-sets')));
        expect(text(t, 'weekly-readout'), '5 sets');
        expect(t.takeException(), isNull);
      });
    }
  }
}
