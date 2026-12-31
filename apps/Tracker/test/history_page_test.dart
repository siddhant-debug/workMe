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

void main() {
  late AppDatabase db;
  late List<Exercise> ex;
  late int plan;
  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue(category: ExerciseCategory.push)).take(3).toList();
    plan = await db.createPlan(longName, [for (final e in ex) e.id]);
  });
  tearDown(() => db.close());

  /// An hour at 40 kg: [reps] for each of the first [exercises].
  Future<int> session(DateTime at, List<int> reps, {int exercises = 1}) async {
    final w = await db.startWorkout(plan, at);
    for (final e in ex.take(exercises)) {
      for (final r in reps) {
        await db.logSet(w, e.id, 40, r, at);
      }
    }
    await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(1200, 3000),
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
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await settle(t);
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  Future<void> open(WidgetTester t, int id) async {
    await t.tap(find.byKey(Key('session-row-$id')));
    await settle(t);
  }

  testWidgets('the card compares with last week up to today', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), [30]); // Wed, 1,200
      await session(DateTime(2026, 12, 9, 9), [10]); // last Wed, 400
      await session(DateTime(2026, 12, 11, 9), [20]); // last Fri, 800
    });
    await pump(t);
    expect(textOf(t, 'week-total'), '1,200 kg');
    expect(textOf(t, 'week-ahead'), '800 kg ahead of last Wednesday');
    expect(find.text('Wed'), findsOneWidget);
    expect(find.text('Fri'), findsOneWidget);
    expect(find.text('Mon'), findsNothing);
    // The past week is one line.
    expect(find.text('Last week'), findsNWidgets(2)); // box and legend
    expect(find.text('1,200 kg · 2 sessions'), findsOneWidget);
  });

  testWidgets('no line and no legend without a last week', (t) async {
    await t.runAsync(() => session(DateTime(2026, 12, 16, 9), [10]));
    await pump(t);
    expect(find.byKey(const Key('week-ahead')), findsNothing);
    expect(find.text('This week'), findsNothing);
  });

  testWidgets('a row names two exercises and counts the rest', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), [10], exercises: 3);
    });
    await pump(t);
    expect(find.text('1,200 kg · Wed 16 Dec · 60 min'), findsOneWidget);
    expect(find.text('${ex[0].name}, ${ex[1].name}, 1 more'), findsOneWidget);
    expect(find.text('40×10'), findsNothing);
    expect(find.byKey(Key('session-row-$id')), findsOneWidget);
  });

  testWidgets('the session page shows changes and compares', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 9, 9), [10]);
      id = await session(DateTime(2026, 12, 16, 9), [8], exercises: 2);
    });
    await pump(t);
    await open(t, id);
    expect(textOf(t, 'session-total'), '640 kg');
    expect(find.text('+60% on last time'), findsOneWidget);
    expect(find.text('2 sets, 2 exercises, 60 min'), findsOneWidget);
    expect(textOf(t, 'session-change-${ex[0].id}'), '−20%');
    expect(textOf(t, 'session-change-${ex[1].id}'), 'first time');
    expect(find.text('40×8'), findsNWidgets(2));
    await t.tap(find.text('Compare with 9 Dec'));
    await settle(t);
    expect(find.text('Compare with 9 Dec'), findsNothing);
  });

  testWidgets('the first session has nothing to compare with', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), [10]);
    });
    await pump(t);
    await open(t, id);
    expect(find.textContaining('last time'), findsNothing);
    expect(find.byKey(const Key('session-compare')), findsNothing);
  });

  testWidgets('sessions of deleted plans are not compared', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 9, 9), [10]);
      id = await session(DateTime(2026, 12, 16, 9), [8]);
      await db.deletePlan(plan);
    });
    await pump(t);
    await open(t, id);
    expect(find.textContaining('last time'), findsNothing);
    expect(find.byKey(const Key('session-compare')), findsNothing);
  });

  testWidgets('a session left without sets has no percentage', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 9, 9), [10]);
      id = await session(DateTime(2026, 12, 16, 9), []);
    });
    await pump(t);
    await open(t, id);
    expect(textOf(t, 'session-total'), '0 kg');
    expect(find.textContaining('last time'), findsNothing);
  });

  testWidgets('deleting from the session page closes it', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), [10]);
    });
    await pump(t);
    await open(t, id);
    await t.tap(find.byTooltip('Options for $longName session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session').last);
    await settle(t);
    expect(find.byKey(const Key('session-card')), findsNothing);
    expect(find.byKey(const Key('history-empty')), findsOneWidget);
  });

  for (final size in phones) {
    for (final text in textScales) {
      testWidgets('fits ${size.width}×${size.height} at $text', (t) async {
        late int id;
        await t.runAsync(() async {
          await session(DateTime(2026, 12, 7, 9), [12], exercises: 3);
          await session(DateTime(2026, 12, 14, 9), [12], exercises: 3);
          id = await session(DateTime(2026, 12, 16, 9), [12], exercises: 3);
        });
        await pump(t, size: size, text: text);
        expect(t.takeException(), isNull);
        await t.scrollUntilVisible(
          find.byKey(Key('session-row-$id')),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await t.drag(find.byType(Scrollable).first, const Offset(0, -80));
        await t.pumpAndSettle();
        await open(t, id);
        expect(t.takeException(), isNull);
      });
    }
  }
}
