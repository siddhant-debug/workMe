import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart'
    show ApplyInterceptor, QueryExecutor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/edit_session_screen.dart';
import 'package:tracker/ui/save_failed.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Tools implements FileTools {
  _Tools(this.dir);

  final Directory dir;

  @override
  Future<String> documentsFolder() async => dir.path;

  @override
  Future<String> scratchFolder() async => dir.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async => false;

  @override
  Future<String?> pickBackup() async => null;
}

/// Holds every write while [held] is set, then fails it when [broken].
class _SlowWrites extends QueryInterceptor {
  Completer<void>? held;
  bool broken = false;

  Future<void> _gate() async {
    await held?.future;
    if (broken) throw Exception('disk full');
  }

  @override
  Future<int> runInsert(QueryExecutor e, String s, List<Object?> a) async {
    await _gate();
    return e.runInsert(s, a);
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String s, List<Object?> a) async {
    await _gate();
    return e.runUpdate(s, a);
  }
}

/// A screen left at once after a change still saves it, or says it could not.
void main() {
  late AppDatabase db;
  late Directory dir;
  late _SlowWrites writes;
  late int plan;
  late Exercise exercise;

  setUp(() async {
    writes = _SlowWrites();
    db = AppDatabase(NativeDatabase.memory().interceptWith(writes));
    dir = Directory.systemTemp.createTempSync('late_failure');
    await db.seedCatalogueIfEmpty();
    exercise = (await db.catalogue()).first;
    plan = await db.createPlan('Push', [exercise.id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 3; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pumpAndSettle();
    }
  }

  /// Opens [screen] over a page with the word "behind".
  Future<void> open(WidgetTester t, Widget screen) async {
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          fileToolsProvider.overrideWithValue(_Tools(dir)),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => screen)),
                child: const Text('behind'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('behind'));
    await settle(t);
  }

  /// Goes back while the writes are held, then lets them run.
  Future<void> leave(WidgetTester t, Type screen) async {
    Navigator.of(t.element(find.byType(screen))).pop();
    await t.pumpAndSettle();
    final gate = writes.held!;
    writes.held = null;
    gate.complete();
    await settle(t);
  }

  Future<(int, WidgetTester)> editor(WidgetTester t) async {
    late int set;
    late WorkoutDetail session;
    await t.runAsync(() async {
      final at = DateTime(2026, 12, 15, 9);
      final w = await db.startWorkout(plan, at);
      set = await db.logSet(w, exercise.id, 40, 10, at);
      await db.finishWorkout(w, at.add(const Duration(minutes: 30)));
      session = (await db.history()).single;
    });
    await open(t, EditSessionScreen(session: session));
    return (set, t);
  }

  testWidgets('leaving Edit session keeps the queued changes', (t) async {
    final (set, _) = await editor(t);
    writes.held = Completer<void>();
    await t.tap(find.byKey(Key('set-$set-reps-up')));
    await t.tap(find.byKey(Key('set-$set-reps-up')));
    await leave(t, EditSessionScreen);

    expect(t.takeException(), isNull);
    final stored = await t.runAsync(() => db.history());
    expect(stored!.single.exercises.single.sets.single.reps, 12);
  });

  testWidgets('a change that fails after Edit session is left says so', (
    t,
  ) async {
    final (set, _) = await editor(t);
    writes
      ..held = Completer<void>()
      ..broken = true;
    await t.tap(find.byKey(Key('set-$set-reps-up')));
    await leave(t, EditSessionScreen);

    expect(t.takeException(), isNull);
    expect(find.text(notSavedText), findsOneWidget);
    expect(dir.listSync(), isNotEmpty); // the error log
  });

  testWidgets('a set that fails after the workout is left says so', (t) async {
    await open(t, WorkoutScreen(planId: plan));
    writes
      ..held = Completer<void>()
      ..broken = true;
    await t.tap(find.textContaining('Log '));
    await leave(t, WorkoutScreen);

    expect(t.takeException(), isNull);
    expect(find.text(notSavedText), findsOneWidget);
    expect(dir.listSync(), isNotEmpty);
  });
}
