import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/settings_screen.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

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

/// Each backup state, as the stored settings and the number of sessions.
const _states = {
  'Nothing yet': (sessions: 0, backup: null),
  'Never backed up': (sessions: 2, backup: null),
  'Backup due': (sessions: 2, backup: '2026-09-01T00:00:00.000'),
  'Backed up': (sessions: 1, backup: '2026-12-20T09:00:00.000'),
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(loadAppFont);

  late AppDatabase db;
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_settings_layout_');
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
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

  for (final state in _states.entries) {
    for (final size in phones) {
      for (final text in textScalesOn(size)) {
        testWidgets('${state.key} fits ${size.width.toInt()}×'
            '${size.height.toInt()} at $text', (t) async {
          await t.runAsync(() async {
            final ex = (await db.catalogue()).first;
            final plan = await db.createPlan('Push', [ex.id]);
            for (var i = 0; i < state.value.sessions; i++) {
              final at = DateTime(2026, 12, 10 + i, 18);
              await db.logSet(
                await db.startWorkout(plan, at),
                ex.id,
                40,
                10,
                at,
              );
            }
            if (state.value.backup case final at?) {
              await db.putSetting('lastBackupAt', at);
              await db.putSetting('sessionsAtBackup', '1');
            }
          });
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                databaseProvider.overrideWith((ref) => db),
                clockProvider.overrideWithValue(
                  () => DateTime(2026, 12, 20, 12),
                ),
                fileToolsProvider.overrideWithValue(_Tools(dir)),
                timersEnabledProvider.overrideWithValue(false),
              ],
              child: MaterialApp(
                theme: buildTheme(),
                builder: (context, app) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(text)),
                  child: app!,
                ),
                home: const SettingsScreen(),
              ),
            ),
          );
          await settle(t);

          expect(find.text(state.key), findsOneWidget);
          expectInside(t, find.text(state.key), size);
          expectTapTarget(t, find.byTooltip('Back'));
          expect(t.takeException(), isNull);

          await t.ensureVisible(find.byTooltip('About backups'));
          await t.pumpAndSettle();
          expectTapTarget(t, find.byTooltip('About backups'));
          await t.tap(find.byTooltip('About backups'));
          await t.pumpAndSettle();
          expect(find.text('About backups'), findsOneWidget);
          expect(t.takeException(), isNull);
          await t.tapAt(const Offset(5, 5)); // closes the sheet
          await t.pumpAndSettle();

          for (final key in ['auto-switch', 'share-errors']) {
            await t.ensureVisible(find.byKey(Key(key)));
            await t.pumpAndSettle();
            expectInside(t, find.byKey(Key(key)), size);
            expect(t.takeException(), isNull);
          }
        });
      }
    }
  }
}
