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
    expect(t.widget<Text>(find.byKey(const Key('week-total'))).data, '1,200');
    expect(find.text('150% of last week\'s 800 kg'), findsOneWidget);
    expect(find.text('Last week'), findsOneWidget);
    // Each past week is a card: its kg large, then its sessions.
    expect(find.text('800'), findsOneWidget);
    // Its row in the card and its entry below.
    expect(find.text('800 kg'), findsNWidgets(2));
    expect(find.text('+100% on the week before'), findsOneWidget);
    // Nothing before it to compare with.
    expect(find.text('Week of 30 Nov'), findsOneWidget);
    expect(find.textContaining('on the week before'), findsOneWidget);
  });

  testWidgets('no ratio without a last week, a loss is coral', (t) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 12, 1, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 11, 24, 9), pushPlan, push, [10, 10]);
    });
    await pumpHistory(t);
    expect(find.byKey(const Key('week-ratio')), findsNothing);
    final loss = t.widget<Text>(find.text('−50% on the week before'));
    expect(loss.style!.color, Tokens.down);
  });

  testWidgets('a session card shows plan, volume, date, length and sets', (
    t,
  ) async {
    await t.runAsync(() async {
      await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10, 9, 8]);
    });
    await pumpHistory(t);
    // The week card's row and the entry.
    expect(find.text('Push day'), findsNWidgets(2));
    expect(find.text('1,080 kg'), findsNWidgets(2));
    expect(find.text('Wed 16 Dec · 60 min'), findsOneWidget);
    expect(find.text(push.name), findsOneWidget);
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
    expect(find.text('Wed 16 Dec'), findsOneWidget);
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
    expect(t.widget<Text>(find.byKey(const Key('week-total'))).data, '400');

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
    expect(find.text('Workout'), findsNWidgets(2));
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
    expect(find.text('Pull day'), findsNWidgets(2));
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

  Finder row(int id) => find.byKey(Key('week-row-$id'));
  Finder inRow(int id, String text) =>
      find.descendant(of: row(id), matching: find.text(text));
  const scrollKey = Key('week-rows-scroll');

  testWidgets('a week card has one row per workout, newest first', (t) async {
    late int mon;
    late int wed;
    late int last;
    await t.runAsync(() async {
      mon = await session(DateTime(2026, 12, 14, 9), pushPlan, push, [10]);
      wed = await session(DateTime(2026, 12, 16, 9), pullPlan, pull, [10, 10]);
      last = await session(DateTime(2026, 12, 8, 9), pushPlan, push, [5]);
    });
    await pumpHistory(t);
    expect(inRow(wed, 'Pull day'), findsOneWidget);
    expect(inRow(wed, 'Wed'), findsOneWidget);
    expect(inRow(wed, '800 kg'), findsOneWidget);
    expect(inRow(mon, 'Push day'), findsOneWidget);
    expect(inRow(mon, 'Mon'), findsOneWidget);
    expect(inRow(mon, '400 kg'), findsOneWidget);
    // A past week's card has them too.
    expect(inRow(last, 'Tue'), findsOneWidget);
    expect(inRow(last, '200 kg'), findsOneWidget);
    expect(t.getTopLeft(row(wed)).dy, lessThan(t.getTopLeft(row(mon)).dy));
    expect(t.getTopLeft(row(mon)).dy, lessThan(t.getTopLeft(row(last)).dy));
    // Under the week's total.
    expect(
      t.getTopLeft(row(wed)).dy,
      greaterThan(t.getBottomLeft(find.byKey(const Key('week-total'))).dy),
    );
    // Two rows need no box to scroll in.
    expect(find.byKey(scrollKey), findsNothing);
  });

  testWidgets('more than two rows scroll in a box that shows part of the '
      'third', (t) async {
    final ids = <int>[];
    await t.runAsync(() async {
      for (final day in [14, 15, 16]) {
        ids.add(
          await session(DateTime(2026, 12, day, 9), pushPlan, push, [day]),
        );
      }
    });
    await pumpHistory(t);
    final box = t.getRect(find.byKey(scrollKey));
    // Newest first: the 16th, the 15th, then the 14th cut off.
    expect(t.getRect(row(ids[1])).bottom, lessThan(box.bottom));
    expect(t.getRect(row(ids[0])).top, lessThan(box.bottom));
    expect(t.getRect(row(ids[0])).bottom, greaterThan(box.bottom));
    await t.drag(find.byKey(scrollKey), const Offset(0, -500));
    await t.pumpAndSettle();
    expect(
      t.getRect(row(ids[0])).bottom,
      lessThanOrEqualTo(t.getRect(find.byKey(scrollKey)).bottom + 0.5),
    );
  });

  testWidgets('a plan tab has no week rows', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(DateTime(2026, 12, 16, 9), pushPlan, push, [10]);
      await session(DateTime(2026, 12, 8, 9), pullPlan, pull, [10]);
    });
    await pumpHistory(t);
    expect(row(id), findsOneWidget);
    await t.tap(find.byKey(const Key('plan-tab-1')));
    await t.pumpAndSettle();
    expect(row(id), findsNothing);
  });
}
