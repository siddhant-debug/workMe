import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/history_view.dart';

void main() {
  late AppDatabase db;
  late Exercise push;
  late Exercise pull;
  late int pushPlan;
  late int pullPlan;

  // Wednesday 16 Dec 2026. Its week starts Monday 14 Dec.
  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    push = (await db.catalogue(category: ExerciseCategory.push)).first;
    pull = (await db.catalogue(category: ExerciseCategory.pull)).first;
    pushPlan = await db.createPlan('Push day', [push.id]);
    pullPlan = await db.createPlan('Pull day', [pull.id]);
  });
  tearDown(() => db.close());

  /// A session with [reps] at 40 kg, [minutes] long.
  Future<int> session(
    DateTime at,
    int plan,
    Exercise ex,
    List<int> reps, {
    int minutes = 60,
  }) async {
    final w = await db.startWorkout(plan, at);
    for (final r in reps) {
      await db.logSet(w, ex.id, 40, r, at);
    }
    await db.finishWorkout(w, at.add(Duration(minutes: minutes)));
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpHistory(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 8000);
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
          home: const Scaffold(body: HistoryView()),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> open(WidgetTester t, int id) async {
    await t.tap(find.byKey(Key('session-row-$id')));
    await settle(t);
  }

  String textOf(WidgetTester t, String key) =>
      t.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets('empty state', (t) async {
    await pumpHistory(t);
    expect(find.byKey(const Key('history-empty')), findsOneWidget);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(find.byKey(const Key('week-total')), findsNothing);
  });

  testWidgets('weeks have a heading with their volume', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10, 10, 10]);
      await session(DateTime(2026, 12, 8, 9), pullPlan, pull, [10, 10]);
      await session(DateTime(2026, 12, 1, 9), pushPlan, push, [10]);
    });
    await pumpHistory(t);
    // This week's total is the hero number.
    expect(textOf(t, 'week-total'), '1,200 kg');
    // Each past week is one line above its sessions.
    expect(find.text('Last week'), findsNWidgets(2)); // the box and the legend
    expect(find.text('800 kg · 1 session'), findsOneWidget);
    expect(find.text('Week of 30 Nov'), findsOneWidget);
    expect(find.text('400 kg · 1 session'), findsOneWidget);
  });

  testWidgets('behind and level with last week', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 12, 9, 9), pushPlan, push, [10, 10]);
    });
    await pumpHistory(t);
    expect(textOf(t, 'week-ahead'), '400 kg behind last Wednesday');

    await t.pumpWidget(const SizedBox());
    await t.runAsync(
      () => session(DateTime(2026, 12, 15, 9), pushPlan, push, [10]),
    );
    await pumpHistory(t);
    expect(textOf(t, 'week-ahead'), 'Level with last Wednesday');
  });

  testWidgets('a loss on the session page is coral', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 9, 9), pushPlan, push, [10, 10]);
      id = await session(DateTime(2026, 12, 16, 9), pushPlan, push, [5]);
    });
    await pumpHistory(t);
    await open(t, id);
    final loss = t.widget<Text>(find.byKey(const Key('set-1-note')));
    expect(loss.data, '−5 reps');
    expect(loss.style!.color, Tokens.down);
  });

  testWidgets('a session row shows plan, volume, date and length, its page '
      'the sets', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10, 9, 8]);
    });
    await pumpHistory(t);
    expect(find.text('Push day'), findsOneWidget);
    expect(find.text('1,080 kg · Wed 16 Dec · 60 min'), findsOneWidget);
    expect(find.text(push.name), findsOneWidget);
    expect(find.text('40×10'), findsNothing);
    await open(t, id);
    // The exercise, and again under "Heaviest set".
    expect(find.text(push.name), findsNWidgets(2));
    expect(find.text('40×10'), findsOneWidget);
    expect(find.text('40×9'), findsOneWidget);
    expect(find.text('40×8'), findsOneWidget);
  });

  testWidgets('a session that never ended shows only the date', (t) async {
    await t.runAsync(() async {
      final w = await db.startWorkout(pushPlan, DateTime(2026, 12, 16, 9));
      await db.logSet(w, push.id, 40, 10, DateTime(2026, 12, 16, 9));
    });
    await pumpHistory(t);
    expect(find.text('400 kg · Wed 16 Dec'), findsOneWidget);
  });

  testWidgets('a plan tab keeps the sessions of that plan', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 15, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 12, 16, 9), pullPlan, pull, [10]);
    });
    await pumpHistory(t);
    Finder card(String plan) => find.byTooltip('Options for $plan session');
    expect(card('Push day'), findsOneWidget);
    expect(card('Pull day'), findsOneWidget);

    await t.tap(find.byKey(const Key('plan-tab-2')));
    await t.pumpAndSettle();
    expect(card('Push day'), findsNothing);
    expect(card('Pull day'), findsOneWidget);
    expect(textOf(t, 'week-total'), '400 kg');

    await t.tap(find.text('Weekly'));
    await t.pumpAndSettle();
    expect(card('Push day'), findsOneWidget);
  });

  testWidgets('one plan has no tabs', (t) async {
    await t.runAsync(
      () => session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]),
    );
    await pumpHistory(t);
    expect(find.text('Weekly'), findsNothing);
  });

  testWidgets('a session of a deleted plan is called Workout', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
      await db.deletePlan(pushPlan);
    });
    await pumpHistory(t);
    expect(find.text('Workout'), findsOneWidget);
  });

  testWidgets('delete asks first, then removes the session', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 12, 15, 9), pullPlan, pull, [10]);
    });
    await pumpHistory(t);

    await t.tap(find.byTooltip('Options for Push day session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session'));
    await t.pumpAndSettle();
    expect(find.text('Delete this session?'), findsOneWidget);
    await t.tap(find.text('Delete session').last);
    await settle(t);

    expect(find.text('Push day'), findsNothing);
    // With one plan left there are no tabs, only the row.
    expect(find.text('Pull day'), findsOneWidget);
    final left = await t.runAsync(() => db.history());
    expect(left!.map((w) => w.workout.id), isNot(contains(id)));
  });

  testWidgets('cancel keeps the session', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
    });
    await pumpHistory(t);
    await t.tap(find.byTooltip('Options for Push day session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await settle(t);
    expect(find.byTooltip('Options for Push day session'), findsOneWidget);
  });

  testWidgets('a week starts Monday at midnight', (t) async {
    late int sunday;
    late int monday;
    await t.runAsync(() async {
      sunday = await session(
        DateTime(2026, 12, 13, 23, 59),
        pushPlan,
        push,
        [5],
      );
      monday = await session(DateTime(2026, 12, 14), pushPlan, push, [10]);
    });
    await pumpHistory(t);
    expect(textOf(t, 'week-total'), '400 kg');
    final box = t.getTopLeft(find.text('200 kg · 1 session')).dy;
    double row(int id) => t.getTopLeft(find.byKey(Key('session-row-$id'))).dy;
    expect(row(monday), lessThan(box));
    expect(row(sunday), greaterThan(box));
  });
}
