import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/auto_backup.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/workout_screen.dart';

class _Tools implements FileTools {
  _Tools(this.dir);
  final Directory dir;
  @override
  Future<String> scratchFolder() async => dir.path;
  @override
  Future<String> documentsFolder() async => dir.path;
  @override
  Future<bool> share(String path, {Rect? origin}) async => true;
  @override
  Future<String?> pickBackup() async => null;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late int planId;
  late Exercise ex;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_auto_');
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).first;
    planId = await db.createPlan('Push', [ex.id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          fileToolsProvider.overrideWithValue(_Tools(dir)),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  Future<void> logAndFinish(WidgetTester t) async {
    await t.tap(find.textContaining(RegExp('^Log ')));
    await settle(t);
    await t.tap(find.byKey(const Key('finish-button')));
    await settle(t);
    await t.tap(find.byKey(const Key('finish-confirm')));
    await settle(t);
    await t.tap(find.byKey(const Key('finished-done')));
    await settle(t);
  }

  group('files', () {
    test('names and reads the day', () {
      final n = autoBackupName(DateTime(2026, 12, 5, 9));
      expect(n, 'auto-2026-12-05.sqlite');
      expect(autoBackupDay('/x/$n'), DateTime(2026, 12, 5));
      expect(autoBackupDay('/x/other.sqlite'), isNull);
    });

    test('keeps the newest $autoBackupKeep and replaces the same day',
        () async {
      for (var d = 1; d <= 10; d++) {
        await writeAutoBackup(db, dir.path, DateTime(2026, 12, d, 20));
      }
      await writeAutoBackup(db, dir.path, DateTime(2026, 12, 10, 22));
      final files = listAutoBackups(dir.path);
      expect(files.length, autoBackupKeep);
      expect(files.first, endsWith('auto-2026-12-10.sqlite'));
      expect(files.last, endsWith('auto-2026-12-04.sqlite'));
    });

    test('a copy opens and holds the data', () async {
      final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
      await db.logSet(w, ex.id, 40, 10, DateTime(2026, 12, 1));
      final path = await writeAutoBackup(db, dir.path, DateTime(2026, 12, 1));
      final copy = AppDatabase(NativeDatabase(File(path)));
      expect((await copy.history()).length, 1);
      await copy.close();
    });

    test('no folder means no copies', () {
      expect(listAutoBackups(dir.path), isEmpty);
    });
  });

  group('screens', () {
    testWidgets('finishing a workout saves a copy', (t) async {
      await pump(t, WorkoutScreen(planId: planId));
      await logAndFinish(t);
      expect(listAutoBackups(dir.path).length, 1);
    });

    testWidgets('switched off, finishing saves nothing', (t) async {
      await t.runAsync(() => db.putSetting('autoBackup', 'off'));
      await pump(t, WorkoutScreen(planId: planId));
      await logAndFinish(t);
      expect(listAutoBackups(dir.path), isEmpty);
    });

    testWidgets('restore from a copy brings the old data back', (t) async {
      await t.runAsync(() async {
        final w = await db.startWorkout(planId, DateTime(2026, 12, 1));
        await db.logSet(w, ex.id, 40, 10, DateTime(2026, 12, 1));
        await writeAutoBackup(db, dir.path, DateTime(2026, 12, 1));
        await db.deleteWorkout(w);
      });
      await pump(t, const SettingsScreen());
      await t.ensureVisible(find.byKey(const Key('restore-auto')));
      await t.tap(find.byKey(const Key('restore-auto')));
      await settle(t);
      await t.tap(find.byKey(const Key('auto-auto-2026-12-01.sqlite')));
      await settle(t);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await settle(t);
      expect((await t.runAsync(() => db.history()))!.length, 1);
    });

    testWidgets('restore with no copies says so', (t) async {
      await pump(t, const SettingsScreen());
      await t.ensureVisible(find.byKey(const Key('restore-auto')));
      await t.tap(find.byKey(const Key('restore-auto')));
      await settle(t);
      expect(find.textContaining('No automatic copies yet'), findsOneWidget);
    });

    testWidgets('the status line shows the automatic copy', (t) async {
      await pump(t, const SettingsScreen());
      expect(find.textContaining('Automatic copy: none yet'), findsOneWidget);

      await t.runAsync(
        () => writeAutoBackup(db, dir.path, DateTime.now()),
      );
      await pump(t, const SizedBox());
      await pump(t, const SettingsScreen());
      expect(
        find.text('Automatic copy: today, on this phone only.'),
        findsOneWidget,
      );
      // It does not turn the red "Never backed up" into a backup.
    });

    testWidgets('the status line says when it is off', (t) async {
      await t.runAsync(() => db.putSetting('autoBackup', 'off'));
      await pump(t, const SettingsScreen());
      expect(find.text('Automatic copy: off'), findsOneWidget);
    });

    testWidgets('the switch is saved', (t) async {
      await pump(t, const SettingsScreen());
      await t.ensureVisible(find.byKey(const Key('auto-switch')));
      await t.tap(find.byKey(const Key('auto-switch')));
      await settle(t);
      expect(await t.runAsync(() => db.setting('autoBackup')), 'off');
    });
  });
}
