import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/error_log.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/sheet_row.dart';

class FakeTools implements FileTools {
  FakeTools(this.dir);

  final Directory dir;
  bool saved = true; // what the share sheet reports
  String? picked;
  final shared = <String>[];
  final origins = <Rect?>[];
  Completer<bool>? gate; // holds the share sheet open

  @override
  Future<String> scratchFolder() async => dir.path;

  @override
  Future<String> documentsFolder() async => dir.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async {
    shared.add(path);
    origins.add(origin);
    return gate?.future ?? saved;
  }

  @override
  Future<String?> pickBackup() async => picked;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late FakeTools tools;
  late int planId;
  late Exercise ex;

  final now = DateTime(2026, 12, 20, 12);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_settings_');
    tools = FakeTools(dir);
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).first;
    planId = await db.createPlan('Push', [ex.id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> session(DateTime at) async {
    final w = await db.startWorkout(planId, at);
    await db.logSet(w, ex.id, 40, 10, at);
  }

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pumpSettings(WidgetTester t, {Widget? home}) async {
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          fileToolsProvider.overrideWithValue(tools),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: home ?? const SettingsScreen(),
        ),
      ),
    );
    await settle(t);
  }

  /// The Restore row, then "From a file" on its sheet.
  Future<void> restoreFromFile(WidgetTester t) async {
    await t.tap(find.byKey(const Key('restore')));
    await settle(t);
    await t.tap(find.byKey(const Key('restore-file')));
    await settle(t);
  }

  Future<File> makeBackupFile() async {
    final other = AppDatabase(NativeDatabase.memory());
    await other.seedCatalogueIfEmpty();
    final e = (await other.catalogue()).first;
    final p = await other.createPlan('Restored plan', [e.id]);
    final w = await other.startWorkout(p, DateTime(2026, 11, 1, 9));
    await other.logSet(w, e.id, 70, 6, DateTime(2026, 11, 1, 9, 5));
    final path = '${dir.path}/their.sqlite';
    await other.exportTo(path);
    await other.close();
    return File(path);
  }

  group('backup status', () {
    testWidgets('says there is nothing to back up before a session', (t) async {
      await pumpSettings(t);
      expect(find.text('Nothing yet'), findsOneWidget);
      expect(find.text('Log a session first.'), findsOneWidget);
    });

    testWidgets('warns when sessions exist and no backup was made', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t);
      expect(find.text('Never backed up'), findsOneWidget);
      expect(find.text('1 session exists only on this phone.'), findsOneWidget);
    });
  });

  group('Back up now', () {
    testWidgets('shares one file that holds the data and marks it done', (
      t,
    ) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t);

      await t.tap(find.byKey(const Key('backup-now')));
      await settle(t);

      expect(tools.shared.single, endsWith('tracker-backup-2026-12-20.sqlite'));
      expect(File(tools.shared.single).existsSync(), isTrue);
      expect(find.text('Backed up'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Everything is in the backup.'), findsOneWidget);

      // The file opens and holds the session.
      final copy = AppDatabase(NativeDatabase(File(tools.shared.single)));
      final history = await t.runAsync(() => copy.history());
      expect(history!.length, 1);
      await t.runAsync(copy.close);

      // And the date is stored, so it is still there next time.
      final stored = await t.runAsync(() => db.setting('lastBackupAt'));
      expect(stored, isNotNull);
    });

    testWidgets('a closed share sheet is not counted as a backup', (t) async {
      tools.saved = false;
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t);

      await t.tap(find.byKey(const Key('backup-now')));
      await settle(t);

      expect(find.text('Never backed up'), findsOneWidget);
      expect(find.textContaining('Not saved'), findsOneWidget);
      expect(await t.runAsync(() => db.setting('lastBackupAt')), isNull);
    });

    testWidgets('new sessions after a backup show up as not saved', (t) async {
      await t.runAsync(() async {
        await session(DateTime(2026, 12, 1, 18));
        await db.putSetting(
          'lastBackupAt',
          DateTime(2026, 12, 2).toIso8601String(),
        );
        await db.putSetting('sessionsAtBackup', '1');
        await session(DateTime(2026, 12, 10, 18));
        await session(DateTime(2026, 12, 12, 18));
      });
      await pumpSettings(t);
      expect(find.text('Backup due'), findsOneWidget);
      expect(find.text('2 weeks ago'), findsOneWidget);
      expect(find.text('2 new sessions not in it.'), findsOneWidget);
    });
  });

  group('Export CSV', () {
    testWidgets('shares a csv with every set', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t);

      await t.tap(find.byKey(const Key('export-csv')));
      await settle(t);

      final path = tools.shared.single;
      expect(path, endsWith('tracker-sets-2026-12-20.csv'));
      final lines = File(path).readAsStringSync().trim().split('\n');
      expect(lines.first, 'date,time,plan,exercise,set,weight_kg,reps');
      expect(lines[1], '2026-12-18,18:00,Push,${ex.name},1,40,10');
      // A CSV is not a backup.
      expect(await t.runAsync(() => db.setting('lastBackupAt')), isNull);
    });

    testWidgets('with no sessions says so and shares nothing', (t) async {
      await pumpSettings(t);
      await t.tap(find.byKey(const Key('export-csv')));
      await settle(t);
      expect(find.text('No sessions to export yet.'), findsOneWidget);
      expect(tools.shared, isEmpty);
    });
  });

  group('Restore', () {
    testWidgets('replaces the data after a confirmation', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      final file = (await t.runAsync(makeBackupFile))!;
      tools.picked = file.path;
      await pumpSettings(t);

      await restoreFromFile(t);
      expect(find.text('Replace everything?'), findsOneWidget);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await settle(t);

      expect(
        find.text('Restored 1 sessions, 1 sets and 1 plans.'),
        findsOneWidget,
      );
      final plans = await t.runAsync(() => db.allDayPlans());
      expect(plans!.map((p) => p.name), ['Restored plan']);
      // The old data is kept in a safety copy.
      expect(File('${dir.path}/before-restore.sqlite').existsSync(), isTrue);
    });

    testWidgets('shows the training settings of the backup', (t) async {
      final file = (await t.runAsync(makeBackupFile))!;
      await t.runAsync(() async {
        final other = AppDatabase(NativeDatabase(file));
        await other.putSetting('name', 'Sam');
        await other.putSetting('repsLow', '6');
        await other.close();
      });
      tools.picked = file.path;
      await pumpSettings(t);

      await restoreFromFile(t);
      expect(find.textContaining('name and training settings'), findsOneWidget);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await settle(t);

      final prefs = ProviderScope.containerOf(
        t.element(find.byType(SettingsScreen)),
      ).read(prefsProvider).value!;
      expect(prefs.name, 'Sam');
      expect(prefs.repsLow, 6);
    });

    testWidgets('Cancel changes nothing', (t) async {
      final file = (await t.runAsync(makeBackupFile))!;
      tools.picked = file.path;
      await pumpSettings(t);

      await restoreFromFile(t);
      await t.tap(find.text('Cancel'));
      await settle(t);

      final plans = await t.runAsync(() => db.allDayPlans());
      expect(plans!.map((p) => p.name), ['Push']);
    });

    testWidgets('choosing no file does nothing', (t) async {
      await pumpSettings(t);
      await restoreFromFile(t);
      expect(find.text('Replace everything?'), findsNothing);
    });

    testWidgets('a file that is not a backup is explained', (t) async {
      final bad = File('${dir.path}/photo.sqlite')..writeAsStringSync('hello');
      tools.picked = bad.path;
      await pumpSettings(t);

      await restoreFromFile(t);
      await t.tap(find.byKey(const Key('restore-confirm')));
      await settle(t);

      expect(find.text('That file is not a PlusOne backup.'), findsOneWidget);
      final plans = await t.runAsync(() => db.allDayPlans());
      expect(plans!.map((p) => p.name), ['Push']);
    });
  });

  group('switches', () {
    testWidgets('rest timer and reminder are saved', (t) async {
      await pumpSettings(t);
      expect(
        t.widget<SwitchListTile>(find.byKey(const Key('rest-switch'))).value,
        isTrue,
      );

      await t.tap(find.byKey(const Key('rest-switch')));
      await settle(t);
      await t.tap(find.byKey(const Key('reminder-switch')));
      await settle(t);

      expect(await t.runAsync(() => db.setting('restTimer')), 'off');
      expect(await t.runAsync(() => db.setting('backupReminder')), 'off');
      expect(
        t.widget<SwitchListTile>(find.byKey(const Key('rest-switch'))).value,
        isFalse,
      );
    });

    testWidgets('start from what is stored', (t) async {
      await t.runAsync(() => db.putSetting('restTimer', 'off'));
      await pumpSettings(t);
      expect(
        t.widget<SwitchListTile>(find.byKey(const Key('rest-switch'))).value,
        isFalse,
      );
    });
  });

  group('Today', () {
    Widget today() => Scaffold(body: TodayView(onStart: () {}));

    testWidgets('shows a note when sessions are not backed up', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t, home: today());
      expect(find.byKey(const Key('backup-note')), findsOneWidget);
      expect(find.textContaining('Not backed up yet'), findsOneWidget);
    });

    testWidgets('shows nothing with no sessions', (t) async {
      await pumpSettings(t, home: today());
      expect(find.byKey(const Key('backup-note')), findsNothing);
    });

    testWidgets('shows nothing when the reminder is off', (t) async {
      await t.runAsync(() async {
        await session(DateTime(2026, 12, 18, 18));
        await db.putSetting('backupReminder', 'off');
      });
      await pumpSettings(t, home: today());
      expect(find.byKey(const Key('backup-note')), findsNothing);
    });

    testWidgets('shows nothing after a fresh backup', (t) async {
      await t.runAsync(() async {
        await session(DateTime(2026, 12, 18, 18));
        await db.putSetting('lastBackupAt', now.toIso8601String());
        await db.putSetting('sessionsAtBackup', '1');
      });
      await pumpSettings(t, home: today());
      expect(find.byKey(const Key('backup-note')), findsNothing);
    });

    testWidgets('tapping the note opens Settings, then it goes away after a '
        'backup', (t) async {
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t, home: today());

      await t.tap(find.byKey(const Key('backup-note')));
      await settle(t);
      expect(find.text('Settings'), findsOneWidget);

      await t.tap(find.byKey(const Key('backup-now')));
      await settle(t);
      await t.pageBack();
      await settle(t);

      expect(find.byKey(const Key('backup-note')), findsNothing);
    });

    testWidgets('the gear opens Settings', (t) async {
      await pumpSettings(t, home: today());
      await t.tap(find.byKey(const Key('settings-button')));
      await settle(t);
      expect(find.text('Your data'), findsOneWidget);
    });
  });

  group('the new layout', () {
    testWidgets('long texts are behind About backups, the two facts are not', (
      t,
    ) async {
      await pumpSettings(t);
      expect(find.textContaining('A backup is one file'), findsNothing);
      expect(find.textContaining('on this phone only'), findsOneWidget);
      expect(find.textContaining('Automatic copy: none yet'), findsOneWidget);

      await t.tap(find.byTooltip('About backups'));
      await settle(t);
      expect(find.textContaining('A backup is one file'), findsOneWidget);
      expect(
        find.textContaining('not the same as a file in Files'),
        findsOneWidget,
      );
    });

    testWidgets('one action at a time: the buttons are off while busy', (
      t,
    ) async {
      final gate = Completer<bool>();
      tools.gate = gate;
      await t.runAsync(() => session(DateTime(2026, 12, 18, 18)));
      await pumpSettings(t);
      VoidCallback? main() =>
          t.widget<FilledButton>(find.byType(FilledButton)).onPressed;
      VoidCallback? row(String key) =>
          t.widget<SheetRow>(find.byKey(Key(key))).onTap;
      const rows = ['export-csv', 'restore'];

      await t.tap(find.byKey(const Key('backup-now')));
      await settle(t);
      expect(main(), isNull);
      for (final key in rows) {
        expect(row(key), isNull, reason: key);
      }

      gate.complete(true);
      await settle(t);
      expect(main(), isNotNull);
      for (final key in rows) {
        expect(row(key), isNotNull, reason: key);
      }
    });

    testWidgets('automatic copy and keep screen on are saved', (t) async {
      await pumpSettings(t);
      await t.tap(find.byKey(const Key('auto-switch')));
      await settle(t);
      await t.tap(find.byKey(const Key('awake-switch')));
      await settle(t);
      expect(await t.runAsync(() => db.setting('autoBackup')), 'off');
      expect(await t.runAsync(() => db.setting('keepAwake')), 'on');
      expect(find.text('Automatic copy: off'), findsOneWidget);
    });

    testWidgets('each share starts at the control that was tapped', (t) async {
      await t.runAsync(() async {
        await session(DateTime(2026, 12, 18, 18));
        await appendError(dir.path, 'boom', null, now);
      });
      await pumpSettings(t);
      for (final key in ['backup-now', 'export-csv', 'share-errors']) {
        final control = find.byKey(Key(key));
        await t.ensureVisible(control);
        await t.pumpAndSettle();
        final rect = t.getRect(control);
        await t.tap(control);
        await settle(t);
        expect(tools.origins.last, rect, reason: key);
      }
      expect(tools.origins, hasLength(3));
    });
  });
}
