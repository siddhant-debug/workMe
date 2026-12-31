import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/error_log.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/edit_session_screen.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/workout_screen.dart';

/// Fixes needed before the App Store, 28 Dec 2026.

class _Tools implements FileTools {
  _Tools(this.dir);

  final Directory dir;
  final shared = <String>[];
  final origins = <Rect?>[];

  @override
  Future<String> scratchFolder() async => dir.path;

  @override
  Future<String> documentsFolder() async => dir.path;

  @override
  Future<bool> share(String path, {Rect? origin}) async {
    shared.add(path);
    origins.add(origin);
    return true;
  }

  @override
  Future<String?> pickBackup() async => null;
}

/// A database whose writes fail while [full] is set, as with no free storage.
class _FullDb extends AppDatabase {
  _FullDb(super.e);

  bool full = false;

  @override
  Future<int> logSet(
    int workoutId,
    int exerciseId,
    double weightKg,
    int reps,
    DateTime at,
  ) {
    if (full) throw const FileSystemException('No space left');
    return super.logSet(workoutId, exerciseId, weightKg, reps, at);
  }

  @override
  Future<void> updateSet(int id, double weightKg, int reps) {
    if (full) throw const FileSystemException('No space left');
    return super.updateSet(id, weightKg, reps);
  }
}

const notSaved = 'Not saved. Check free storage and try again.';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late _FullDb db;
  late Directory dir;
  late _Tools tools;
  late int planId;
  late Exercise ex;

  final now = DateTime(2026, 12, 20, 12);

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_store_');
    tools = _Tools(dir);
    db = _FullDb(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    // Past the first-launch setup.
    await db.putSetting('setupDone', 'on');
    ex = (await db.catalogue()).firstWhere(
      (e) => e.name == 'Barbell bench press',
    );
    planId = await db.createPlan('Push', [ex.id]);
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t,
    Widget home, {
    Future<AppDatabase> Function()? open,
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith(
            (ref) => open == null ? db : open(),
          ),
          clockProvider.overrideWithValue(() => now),
          fileToolsProvider.overrideWithValue(tools),
          timersEnabledProvider.overrideWithValue(false),
          tapGapProvider.overrideWithValue(Duration.zero),
        ],
        child: MaterialApp(theme: buildTheme(), home: home),
      ),
    );
    await settle(t);
  }

  Future<int> session() async {
    final w = await db.startWorkout(planId, now);
    await db.logSet(w, ex.id, 40, 10, now);
    await db.finishWorkout(w, now);
    return w;
  }

  group('sharing', () {
    testWidgets('backup and CSV say where the share sheet starts', (t) async {
      await session();
      await pump(t, const SettingsScreen(), size: const Size(1200, 3000));
      await t.tap(find.byKey(const Key('backup-now')));
      await settle(t);
      await t.tap(find.byKey(const Key('export-csv')));
      await settle(t);
      expect(tools.origins, hasLength(2));
      for (final origin in tools.origins) {
        expect(origin, isNotNull);
        expect(origin!.isEmpty, isFalse);
      }
    });
  });

  group('database will not open', () {
    testWidgets('one screen with a way out, and Try again works', (t) async {
      var broken = true;
      File('${dir.path}/tracker.sqlite').writeAsStringSync('damaged');
      await pump(
        t,
        const Shell(),
        open: () async {
          if (broken) throw const FileSystemException('damaged');
          return db;
        },
      );
      expect(find.text('Your log could not be opened'), findsOneWidget);
      expect(find.textContaining('Do not delete the app'), findsOneWidget);
      expect(find.byKey(const Key('tab-bar-fade')), findsNothing);

      await t.tap(find.byKey(const Key('db-share')));
      await settle(t);
      expect(tools.shared.single, endsWith('tracker.sqlite'));
      expect(tools.origins.single, isNotNull);

      broken = false;
      await t.tap(find.byKey(const Key('db-retry')));
      await settle(t);
      expect(find.text('Your log could not be opened'), findsNothing);
      expect(find.byKey(const Key('tab-bar-fade')), findsOneWidget);
    });
  });

  group('failed saves', () {
    testWidgets('Log set says so and leaves no empty session', (t) async {
      await pump(t, WorkoutScreen(planId: planId));
      final logButton = find.textContaining(RegExp('^Log '));
      db.full = true;
      await t.tap(logButton);
      await settle(t);
      expect(find.text(notSaved), findsOneWidget);
      expect(find.text('Set 1 of 3'), findsOneWidget);
      expect(await db.workoutStartDates(), isEmpty);

      db.full = false;
      await t.tap(find.byTooltip('Close'));
      await settle(t);
      await t.tap(logButton);
      await settle(t);
      expect(find.text('Set 2 of 3'), findsOneWidget);
      expect(await db.workoutStartDates(), hasLength(1));
    });

    testWidgets('Edit session says so, shows the stored value, and the next '
        'edit is saved', (t) async {
      final w = await session();
      final detail = (await db.history()).single;
      await pump(t, EditSessionScreen(session: detail));

      final up = find.byKey(
        Key('set-${detail.exercises.single.sets.single.id}-reps-up'),
      );
      db.full = true;
      await t.tap(up);
      await settle(t);
      expect(find.text(notSaved), findsOneWidget);
      expect(find.text('11'), findsNothing);

      db.full = false;
      await t.tap(up);
      await settle(t);
      expect((await db.setsOfWorkout(w)).single.reps, 11);
    });
  });

  group('backup from a newer version', () {
    test('is refused and nothing is replaced', () async {
      await session();
      final path = '${dir.path}/newer.sqlite';
      final newer = AppDatabase(NativeDatabase(File(path)));
      await newer.seedCatalogueIfEmpty();
      await newer.customStatement('PRAGMA user_version = 99');
      await newer.close();

      await expectLater(
        db.restoreFrom(path),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            'This backup is from a newer version. Update the app first.',
          ),
        ),
      );
      expect(await db.workoutStartDates(), hasLength(1));
    });
  });

  group('error log', () {
    test('adds errors and stays small', () async {
      for (var i = 0; i < 400; i++) {
        await appendError(dir.path, 'error $i ${'x' * 500}', null, now);
      }
      final file = File(errorLogPath(dir.path));
      expect(file.lengthSync(), lessThanOrEqualTo(errorLogLimit));
      expect(file.readAsStringSync(), contains('error 399'));
    });

    test('never throws', () async {
      await appendError('${dir.path}/missing/folder', 'x', null, now);
    });
  });

  group('About', () {
    testWidgets('privacy policy and licences are in Settings', (t) async {
      await pump(t, const SettingsScreen(), size: const Size(1200, 3000));
      expect(find.byKey(const Key('licences')), findsOneWidget);
      await t.tap(find.byKey(const Key('privacy')));
      await settle(t);
      expect(find.text('Privacy'), findsOneWidget);
      expect(find.textContaining('stays on your phone'), findsOneWidget);
    });

    testWidgets('the error log can be shared once there is one', (t) async {
      await pump(t, const SettingsScreen(), size: const Size(1200, 3000));
      await t.tap(find.byKey(const Key('share-errors')));
      await settle(t);
      expect(find.text('No errors recorded.'), findsOneWidget);
      await t.runAsync(() => appendError(dir.path, 'boom', null, now));
      await t.tap(find.byKey(const Key('share-errors')));
      await settle(t);
      expect(tools.shared.single, errorLogPath(dir.path));
    });
  });

  group('release files', () {
    test('iPhone only', () {
      final project = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      final families = RegExp(
        r'TARGETED_DEVICE_FAMILY = (.+);',
      ).allMatches(project).map((m) => m[1]!.replaceAll('"', ''));
      expect(families, isNotEmpty);
      expect(families.toSet(), {'1'});
    });

    test('the privacy manifest is in the app target', () {
      final manifest = File('ios/Runner/PrivacyInfo.xcprivacy');
      expect(manifest.existsSync(), isTrue);
      expect(manifest.readAsStringSync(), contains('C617.1'));
      expect(
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
        contains('PrivacyInfo.xcprivacy in Resources'),
      );
    });

    test('the name under the icon is PlusOne', () {
      expect(
        File('ios/Runner/Info.plist').readAsStringSync(),
        matches(
          r'<key>CFBundleDisplayName</key>\s*'
          r'<string>\$\(APP_DISPLAY_NAME\)</string>',
        ),
      );
      for (final name in ['Debug', 'Release']) {
        final config = File(
          'ios/Flutter/$name.xcconfig',
        ).readAsStringSync();
        expect(
          config,
          matches(RegExp(r'^APP_DISPLAY_NAME ?= ?PlusOne$', multiLine: true)),
          reason: name,
        );
      }
    });

    test('the app id is unchanged unless a test copy asks for a suffix', () {
      final project = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      final ids = [
        for (final m in RegExp(
          r'PRODUCT_BUNDLE_IDENTIFIER = (.+);',
        ).allMatches(project))
          m[1]!.replaceAll('"', ''),
      ].where((id) => !id.endsWith('.RunnerTests')).toList();
      expect(ids, hasLength(3));
      expect(ids.toSet(), {r'com.siddhanttomar.tracker$(APP_ID_SUFFIX)'});
      for (final name in ['Debug', 'Release']) {
        final config = File(
          'ios/Flutter/$name.xcconfig',
        ).readAsStringSync();
        expect(
          config,
          matches(RegExp(r'^APP_ID_SUFFIX ?=[ \t]*$', multiLine: true)),
          reason: name,
        );
      }
    });

    test('the launch screen is not white', () {
      final storyboard = File(
        'ios/Runner/Base.lproj/LaunchScreen.storyboard',
      ).readAsStringSync();
      expect(storyboard, isNot(contains('red="1" green="1" blue="1"')));
    });
  });
}
