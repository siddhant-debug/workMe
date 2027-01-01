import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/session_screen.dart';
import 'package:tracker/ui/widgets/round_back_button.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late Exercise bar; // 2.5 kg a step
  late Exercise other;
  late Exercise body;
  late int plan;
  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);
  final before = DateTime(2026, 12, 9, 9);
  final today = DateTime(2026, 12, 16, 9);

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue(category: ExerciseCategory.push);
    final bars = all.where((e) => e.equipment == 'Barbell').toList();
    bar = bars[0];
    other = bars[1];
    body = all.firstWhere((e) => e.equipment == 'Bodyweight');
    plan = await db.createPlan('Push', [bar.id, other.id, body.id]);
  });
  tearDown(() => db.close());

  /// A workout of [sets], an hour long unless [finish] is false.
  Future<int> session(
    DateTime at,
    Map<Exercise, List<(double, int)>> sets, {
    int? planId,
    bool finish = true,
  }) async {
    final w = await db.startWorkout(planId ?? plan, at);
    for (final entry in sets.entries) {
      for (final (kg, reps) in entry.value) {
        await db.logSet(w, entry.key.id, kg, reps, at);
      }
    }
    if (finish) await db.finishWorkout(w, at.add(const Duration(hours: 1)));
    return w;
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    int id, {
    Size size = const Size(400, 3000),
    double text = 1,
    bool behind = false, // opened from a screen underneath
    Future<void> Function()? reload, // holds back each read of the history
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          if (reload != null)
            historyProvider.overrideWith((ref) async {
              await reload();
              return db.history();
            }),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: behind
              ? Builder(
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SessionScreen(sessionId: id),
                      ),
                    ),
                    child: const Text('before'),
                  ),
                )
              : SessionScreen(sessionId: id),
        ),
      ),
    );
    await settle(t);
    if (behind) {
      await t.tap(find.text('before'));
      await settle(t);
    }
  }

  Finder key(String k) => find.byKey(Key(k));

  String textOf(WidgetTester t, String k) {
    final w = t.widget<Text>(key(k));
    return w.data ?? w.textSpan!.toPlainText();
  }

  Finder inExercise(Exercise e, String k) =>
      find.descendant(of: key('session-exercise-${e.id}'), matching: key(k));

  Text rowText(WidgetTester t, Exercise e, String k) =>
      t.widget<Text>(inExercise(e, k));

  testWidgets('the card, the tiles and the heaviest set', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10)],
      });
      id = await session(today, {
        bar: [(40, 10), (50, 6)],
        other: [(30, 8)],
      });
    });
    await pump(t, id);
    expect(find.text('Push'), findsOneWidget);
    expect(key('session-done'), findsOneWidget);
    expect(textOf(t, 'session-total'), '940 kg');
    expect(textOf(t, 'session-change'), '+540 kg, +135% on 9 Dec');
    expect(
      find.descendant(of: key('session-older'), matching: find.text('400 kg')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: key('session-newer'), matching: find.text('940 kg')),
      findsOneWidget,
    );
    expect(find.text('Compare with 9 Dec'), findsOneWidget);
    expect(textOf(t, 'session-sets'), '3');
    expect(textOf(t, 'session-reps'), '24');
    expect(textOf(t, 'session-minutes'), '60');
    expect(textOf(t, 'session-heaviest-set'), '50 kg × 6');
    expect(textOf(t, 'session-heaviest-name'), bar.name);
  });

  testWidgets('each set shows its change, the best one picked out', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10), (50, 8), (45, 8)],
      });
      id = await session(today, {
        bar: [(40, 10), (52.5, 8), (42.5, 8), (40, 8)],
      });
    });
    await pump(t, id);
    expect(rowText(t, bar, 'set-1-value').data, '40×10');
    expect(rowText(t, bar, 'set-1-note').data, 'Same as last time');
    expect(rowText(t, bar, 'set-2-note').data, '+2.5 kg');
    expect(rowText(t, bar, 'set-2-note').style!.color, Tokens.accent);
    expect(rowText(t, bar, 'set-3-note').data, '−2.5 kg');
    expect(rowText(t, bar, 'set-3-note').style!.color, Tokens.down);
    // One set more than last time.
    expect(rowText(t, bar, 'set-4-note').data, '');
    expect(rowText(t, bar, 'set-2-value').style!.color, Tokens.accent);
    expect(rowText(t, bar, 'set-1-value').style!.color, Tokens.text);
    expect(textOf(t, 'session-kg-${bar.id}'), '1,480 kg');
  });

  testWidgets('next time comes from these sets', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10), (40, 10), (40, 10)],
        other: [(30, 9)],
      });
    });
    await pump(t, id);
    expect(
      textOf(t, 'session-next-${bar.id}'),
      'Next time 42.5×8 on every set',
    );
    expect(
      textOf(t, 'session-next-${other.id}'),
      'Next time 30×10 on every set',
    );
  });

  testWidgets('no next time once the exercise was trained again', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(before, {
        bar: [(40, 10)],
        other: [(30, 9)],
      });
      await session(today, {
        bar: [(40, 10)],
      });
    });
    await pump(t, id);
    expect(key('session-next-${bar.id}'), findsNothing);
    expect(key('session-next-${other.id}'), findsOneWidget);
  });

  testWidgets('a change is against the exercise in any plan', (t) async {
    late int id;
    await t.runAsync(() async {
      final legs = await db.createPlan('Legs', [bar.id]);
      await session(before, {
        bar: [(30, 10)],
      }, planId: legs);
      id = await session(today, {
        bar: [(40, 10)],
      });
    });
    await pump(t, id);
    expect(rowText(t, bar, 'set-1-note').data, '+10 kg');
    // No earlier Push, so nothing to compare the workout with.
    expect(key('session-change'), findsNothing);
    expect(key('session-older'), findsNothing);
    expect(key('session-compare'), findsNothing);
  });

  testWidgets('first time', (t) async {
    late int id;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10), (40, 9)],
      });
    });
    await pump(t, id);
    expect(rowText(t, bar, 'set-1-note').data, 'First time');
    expect(rowText(t, bar, 'set-2-note').data, '');
    expect(key('session-change'), findsNothing);
    expect(key('session-compare'), findsNothing);
  });

  testWidgets('a deleted plan is not compared', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10)],
      });
      id = await session(today, {
        bar: [(40, 8)],
      });
      await db.deletePlan(plan);
    });
    await pump(t, id);
    expect(key('session-change'), findsNothing);
    expect(key('session-compare'), findsNothing);
  });

  testWidgets('never finished', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10)],
      });
      id = await session(today, {
        bar: [(40, 8)],
      }, finish: false);
    });
    await pump(t, id);
    expect(key('session-done'), findsNothing);
    expect(key('session-minutes'), findsNothing);
    expect(textOf(t, 'session-sets'), '1');
    expect(find.text('not finished'), findsOneWidget);
  });

  testWidgets('no sets', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10)],
      });
      id = await session(today, {});
    });
    await pump(t, id);
    expect(textOf(t, 'session-total'), '0 kg');
    expect(key('session-change'), findsNothing);
    expect(key('session-compare'), findsNothing);
    expect(key('session-heaviest'), findsNothing);
  });

  testWidgets('all bodyweight', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        body: [(0, 10)],
      });
      id = await session(today, {
        body: [(0, 12), (0, 9)],
      });
    });
    await pump(t, id);
    expect(key('session-heaviest'), findsNothing);
    expect(textOf(t, 'session-kg-${body.id}'), '21 reps');
    expect(rowText(t, body, 'set-1-note').data, '+2 reps');
    // Nothing was lifted on either day, so there is no share to show.
    expect(key('session-change'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('the same volume as last time', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(40, 10)],
      });
      id = await session(today, {
        bar: [(40, 10)],
      });
    });
    await pump(t, id);
    expect(textOf(t, 'session-change'), 'Same as 9 Dec');
  });

  testWidgets('half a kilo reads the same in the total and on its bar', (
    t,
  ) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(22.5, 8)],
      });
      id = await session(today, {
        bar: [(22.5, 7)],
      });
    });
    await pump(t, id);
    expect(textOf(t, 'session-total'), '157.5 kg');
    expect(textOf(t, 'session-kg-${bar.id}'), '157.5 kg');
    expect(
      find.descendant(
        of: key('session-newer'),
        matching: find.text('157.5 kg'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a change too small for a percent leaves it out', (t) async {
    late int id;
    await t.runAsync(() async {
      await session(before, {
        bar: [(100, 10)],
      });
      id = await session(today, {
        bar: [(99.75, 10)],
      });
    });
    await pump(t, id);
    expect(textOf(t, 'session-change'), '−2.5 kg on 9 Dec');
  });

  testWidgets('the heaviest set is from any exercise, bodyweight aside', (
    t,
  ) async {
    late int id;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10)],
        other: [(60, 5)],
        body: [(80, 5)],
      });
    });
    await pump(t, id);
    expect(textOf(t, 'session-heaviest-set'), '60 kg × 5');
    expect(textOf(t, 'session-heaviest-name'), other.name);
  });

  testWidgets('two sessions of a plan in a day are told apart by time', (
    t,
  ) async {
    late int id;
    await t.runAsync(() async {
      await session(today, {
        bar: [(40, 10)],
      });
      id = await session(DateTime(2026, 12, 16, 17, 30), {
        bar: [(40, 11)],
      });
    });
    await pump(t, id);
    expect(textOf(t, 'session-change'), '+40 kg, +10% on 16 Dec, 09:00');
    expect(find.text('16 Dec, 17:30'), findsOneWidget);
    expect(find.text('Compare with 16 Dec, 09:00'), findsOneWidget);
  });

  testWidgets('an edit on the page changes its figures', (t) async {
    late int id;
    late int set;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10)],
      });
      set = (await db.history()).single.exercises.single.sets.single.id;
    });
    await pump(t, id);
    await t.tap(find.byTooltip('Options for Push session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit session'));
    await settle(t);
    await t.tap(key('set-$set-weight-up'));
    await settle(t);
    await t.pageBack();
    await settle(t);
    expect(textOf(t, 'session-total'), '425 kg');
    expect(textOf(t, 'session-heaviest-set'), '42.5 kg × 10');
  });

  /// Opens Edit from the page and deletes the set [set].
  Future<void> deleteFromEdit(WidgetTester t, int set) async {
    await t.tap(find.byTooltip('Options for Push session'));
    await t.pumpAndSettle();
    await t.tap(find.text('Edit session'));
    await settle(t);
    await t.tap(key('set-$set-delete'));
    await t.pumpAndSettle();
    await t.tap(key('delete-set-confirm'));
    await settle(t);
  }

  testWidgets('deleting every set in Edit closes the page too', (t) async {
    late int id;
    late int set;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10)],
      });
      set = (await db.history()).single.exercises.single.sets.single.id;
    });
    await pump(t, id, behind: true);
    await deleteFromEdit(t, set);
    expect(find.byType(SessionScreen), findsNothing);
    expect(find.text('before'), findsOneWidget);
  });

  testWidgets('Back while the history reloads closes one page only', (t) async {
    late int id;
    late int set;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10)],
      });
      set = (await db.history()).single.exercises.single.sets.single.id;
    });
    Completer<void>? held;
    await pump(t, id, behind: true, reload: () async => held?.future);
    final gate = held = Completer<void>();
    // Edit closes, and Back is tapped before the reload is in.
    await deleteFromEdit(t, set);
    await t.tap(find.byType(RoundBackButton));
    await t.pump();
    gate.complete();
    await settle(t);
    expect(find.text('before'), findsOneWidget);
    expect(find.byType(SessionScreen), findsNothing);
  });

  testWidgets('deleting one of several sets in Edit stays on the page', (
    t,
  ) async {
    late int id;
    late int set;
    await t.runAsync(() async {
      id = await session(today, {
        bar: [(40, 10), (40, 9)],
      });
      set = (await db.history()).single.exercises.single.sets.first.id;
    });
    await pump(t, id, behind: true);
    await deleteFromEdit(t, set);
    await t.pageBack();
    await settle(t);
    expect(find.byType(SessionScreen), findsOneWidget);
    expect(textOf(t, 'session-sets'), '1');
  });

  for (final size in phones) {
    for (final scale in textScalesOn(size)) {
      testWidgets('fits ${size.width}×${size.height} at $scale', (t) async {
        late int id;
        await t.runAsync(() async {
          await session(before, {
            bar: [(9000, 100), (9000, 100)],
          });
          final long = await db.createPlan(longName, [bar.id]);
          await session(before, {
            bar: [(9000, 100)],
          }, planId: long);
          id = await session(today, {
            bar: [(9999.5, 100), (9000, 99)],
            body: [(12.5, 100)],
          }, planId: long);
        });
        await pump(t, id, size: size, text: scale);
        expect(t.takeException(), isNull);
        await t.scrollUntilVisible(
          key('session-exercise-${body.id}'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(t.takeException(), isNull);
      });
    }
  }
}
