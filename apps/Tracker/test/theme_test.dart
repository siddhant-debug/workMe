import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/file_tools.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/logic/workout_summary.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/compare_screen.dart';
import 'package:tracker/ui/finished_screen.dart';
import 'package:tracker/ui/history_view.dart';
import 'package:tracker/ui/session_screen.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/progress_view.dart';
import 'package:tracker/ui/settings_screen.dart';
import 'package:tracker/ui/today_view.dart';
import 'package:tracker/ui/widgets/panel_page.dart';
import 'package:tracker/ui/widgets/sheen.dart';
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

const _ids = [
  'ultraviolet',
  'orange',
  'yellow',
  'lime',
  'tangerine',
  'redgold',
];

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  late AppDatabase db;
  late Directory dir;
  late Exercise bench;
  late int push;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tracker_theme_');
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    // Past the first-launch setup.
    await db.putSetting('setupDone', 'on');
    bench = (await db.catalogue()).first;
    push = await db.createPlan('Push', [bench.id]);
  });
  tearDown(() async {
    Tokens.use('ultraviolet');
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await t.pumpAndSettle();
    }
  }

  Future<void> log(DateTime at, double kg, List<int> reps) async {
    final w = await db.startWorkout(push, at);
    for (final r in reps) {
      await db.logSet(w, bench.id, kg, r, at);
    }
    await db.finishWorkout(w, at.add(const Duration(minutes: 40)));
  }

  Future<void> pump(WidgetTester t, Widget app) async {
    t.view.physicalSize = const Size(600, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
          fileToolsProvider.overrideWithValue(_Tools(dir)),
        ],
        child: app,
      ),
    );
    await settle(t);
  }

  Future<void> pumpScreen(WidgetTester t, Widget home) => pump(
    t,
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: home),
    ),
  );

  group('palettes', () {
    test('there are six, in this order, ultraviolet first', () {
      expect([for (final p in Tokens.palettes) p.id], _ids);
      expect(Tokens.palette.id, 'ultraviolet');
    });

    for (final id in _ids) {
      test('$id can be read', () {
        Tokens.use(id);
        void atLeast(double ratio, Color a, Color b, String what) => expect(
          Tokens.contrast(a, b),
          greaterThanOrEqualTo(ratio),
          reason: what,
        );
        atLeast(4.5, Tokens.text, Tokens.bg, 'text on bg');
        atLeast(4.5, Tokens.muted, Tokens.bg, 'muted on bg');
        atLeast(4.5, Tokens.bg, Tokens.accent, 'bg on accent');
        atLeast(4.5, Tokens.onHero, Tokens.hero, 'onHero on hero');
        atLeast(3, Tokens.heroAccent, Tokens.hero, 'heroAccent on hero');
        atLeast(3, Tokens.down, Tokens.bg, 'down on bg');
        // The volume change is small text.
        for (final c in [Tokens.heroAccent, Tokens.down]) {
          atLeast(
            4.5,
            Tokens.onCard(c, min: 4.5),
            Tokens.hero,
            'change on hero',
          );
        }
        if (Tokens.darkCards) {
          final [fourth, fifth] = [
            for (final t in Tokens.tiles.skip(3)) t.fill,
          ];
          atLeast(1.5, fourth, Tokens.bg, 'fourth tile on the page');
          atLeast(1.5, fifth, Tokens.bg, 'fifth tile on the page');
          atLeast(1.5, fourth, fifth, 'fourth and fifth tile');
        }
        for (final (i, tile) in Tokens.tiles.indexed) {
          atLeast(4.5, tile.text, tile.fill, 'text on tile $i');
          atLeast(4.5, tile.small, tile.fill, 'small text on tile $i');
        }
        atLeast(4.5, Tokens.text, Tokens.deep, 'text on deep');
        // No two of the five tiles look the same.
        expect({for (final t in Tokens.tiles) t.fill}, hasLength(5));
        // A helping muscle never looks like a main one.
        expect(Tokens.helping, isNot(Tokens.accent));
      });
    }

    test('an unknown value falls back to the default', () {
      Tokens.use('orange');
      Tokens.use('no such theme');
      expect(Tokens.palette.id, 'ultraviolet');
      Tokens.use('orange');
      Tokens.use(null);
      expect(Tokens.palette.id, 'ultraviolet');
    });
  });

  group('the choice', () {
    test('is saved and loaded', () async {
      final first = ProviderContainer(
        overrides: [databaseProvider.overrideWith((ref) => db)],
      );
      addTearDown(first.dispose);
      expect(await first.read(themeProvider.future), 'ultraviolet');
      await first.read(themeProvider.notifier).choose('lime');
      expect(await db.setting('theme'), 'lime');

      final second = ProviderContainer(
        overrides: [databaseProvider.overrideWith((ref) => db)],
      );
      addTearDown(second.dispose);
      expect(await second.read(themeProvider.future), 'lime');
    });

    testWidgets('applies at app start', (t) async {
      await t.runAsync(() => db.putSetting('theme', 'yellow'));
      await t.runAsync(() => log(DateTime(2026, 12, 8, 9), 50, [8]));
      await pump(t, const TrackerApp());
      expect(Tokens.palette.id, 'yellow');
      expect(
        t.widget<Sheen>(find.byKey(const Key('today-card'))).color,
        Tokens.hero,
      );
      final title = t.widget<Text>(find.byKey(const Key('today-title')));
      expect(title.style!.color, Tokens.heroAccent);
      expect(
        Theme.of(t.element(find.byType(TodayView))).scaffoldBackgroundColor,
        Tokens.bg,
      );
    });

    testWidgets('in Settings repaints at once and stays there', (t) async {
      await t.runAsync(() => log(DateTime(2026, 12, 8, 9), 50, [8]));
      await pump(t, const TrackerApp());
      await t.tap(find.byKey(const Key('settings-button')));
      await settle(t);

      for (final id in _ids) {
        final row = find.byKey(Key('theme-$id'));
        expect(row, findsOneWidget);
        expect(t.getSize(row).height, greaterThanOrEqualTo(44));
      }

      await t.tap(find.byKey(const Key('theme-orange')));
      await settle(t);

      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(Tokens.palette.id, 'orange');
      expect(await t.runAsync(() => db.setting('theme')), 'orange');
      // A heading that was built const has its new colour too.
      final title = t.widget<RichText>(
        find.descendant(
          of: find.text('Settings'),
          matching: find.byType(RichText),
        ),
      );
      expect(title.text.style!.color, Tokens.text);
      // The one in use is outlined.
      final tile = t.widget<Container>(
        find
            .descendant(
              of: find.byKey(const Key('theme-orange')),
              matching: find.byType(Container),
            )
            .first,
      );
      expect((tile.foregroundDecoration! as BoxDecoration).border, isNotNull);
      // The hero card is repainted.
      final boxes = t.widgetList<DecoratedBox>(find.byType(DecoratedBox));
      expect(
        boxes.any((b) => (b.decoration as BoxDecoration).color == Tokens.hero),
        isTrue,
      );

      // The screen under Settings is repainted as well.
      await t.tap(find.byTooltip('Back'));
      await settle(t);
      final start = t.widget<Text>(find.byKey(const Key('today-title')));
      expect(start.style!.color, Tokens.heroAccent);
    });
  });

  /// Every text and icon on a hero card, against what is right behind it.
  void expectReadableCards(WidgetTester t, {Finder? card}) {
    final found = find.descendant(
      of: card ?? find.byType(OnHero),
      matching: find.byType(RichText),
    );
    expect(found, findsWidgets);
    for (final e in found.evaluate()) {
      final span = (e.widget as RichText).text;
      var behind = Tokens.hero;
      e.visitAncestorElements((a) {
        final w = a.widget;
        if (w is OnHero) return false;
        final fill = switch (w) {
          Material() => w.color,
          DecoratedBox(decoration: final BoxDecoration d) => d.color,
          ColoredBox() => w.color,
          _ => null,
        };
        if (fill != null && fill.a == 1) {
          behind = fill;
          return false;
        }
        return true;
      });
      expect(
        Tokens.contrast(span.style!.color!, behind),
        greaterThanOrEqualTo(3),
        reason: '"${span.toPlainText()}" in ${Tokens.palette.id}',
      );
    }
  }

  /// Every text and icon of [screen], cards or not, against what is right
  /// behind it.
  void expectReadableWords(WidgetTester t, Finder screen) {
    final words = find.descendant(of: screen, matching: find.byType(RichText));
    expect(words, findsWidgets);
    for (final e in words.evaluate()) {
      final span = (e.widget as RichText).text;
      var behind = Tokens.bg;
      e.visitAncestorElements((a) {
        final fill = switch (a.widget) {
          Material(:final color) => color,
          DecoratedBox(decoration: final BoxDecoration d) => d.color,
          ColoredBox(:final color) => color,
          _ => null,
        };
        if (fill != null && fill.a == 1) {
          behind = fill;
          return false;
        }
        return true;
      });
      expect(
        Tokens.contrast(span.style!.color!, behind),
        greaterThanOrEqualTo(3),
        reason: '"${span.toPlainText()}" in ${Tokens.palette.id}',
      );
    }
  }

  for (final id in _ids) {
    group('cards in $id', () {
      setUp(() => Tokens.use(id));

      testWidgets('Today, with a split', (t) async {
        await t.runAsync(() async {
          final split = await db.saveSplit(name: 'Week', days: [push, null]);
          await db.setActiveSplit(split);
          await log(DateTime(2026, 12, 8, 9), 50, [8, 8, 8]);
        });
        await pumpScreen(t, TodayView(onStart: () {}));
        expectReadableCards(t);
      });

      testWidgets('Today, done', (t) async {
        await t.runAsync(() => log(DateTime(2026, 12, 16, 9), 50, [8]));
        await pumpScreen(t, TodayView(onStart: () {}));
        expectReadableCards(t);
      });

      testWidgets('Today, no plans', (t) async {
        await t.runAsync(() => db.deletePlan(push));
        await pumpScreen(t, TodayView(onStart: () {}));
        // No hero card here: the words and buttons on the page itself.
        expect(find.byKey(const Key('today-no-plan')), findsOneWidget);
        expectReadableWords(t, find.byType(TodayView));
      });

      testWidgets('Workout tab, following a split', (t) async {
        await t.runAsync(() async {
          final split = await db.saveSplit(name: 'Week', days: [push, null]);
          await db.setActiveSplit(split);
        });
        await pumpScreen(t, const PlansView());
        // The next workout's card, then the followed split's.
        expect(find.byKey(const Key('next-card')), findsOneWidget);
        expectReadableCards(t);
        await t.tap(find.byKey(const Key('workout-tab-splits')));
        await settle(t);
        expect(find.byKey(const Key('followed-split')), findsOneWidget);
        expectReadableCards(t);

        // The dialog opened from the card keeps its own colours.
        await t.tap(find.byTooltip('Options for Week'));
        await settle(t);
        final item = t.widget<RichText>(
          find.descendant(
            of: find.text('Delete'),
            matching: find.byType(RichText),
          ),
        );
        expect(
          Tokens.contrast(item.text.style!.color!, Tokens.control),
          greaterThanOrEqualTo(3),
        );
        await t.tap(find.text('Delete'));
        await settle(t);
        final label = t.widget<RichText>(
          find.descendant(
            of: find.text('Delete split'),
            matching: find.byType(RichText),
          ),
        );
        expect(
          Tokens.contrast(label.text.style!.color!, Tokens.control),
          greaterThanOrEqualTo(3),
        );
      });

      testWidgets('Workout tab, pick a split', (t) async {
        await pumpScreen(t, const PlansView());
        // No hero card here: the words and buttons on the page itself.
        expect(find.text('Pick a split'), findsOneWidget);
        expectReadableWords(t, find.byType(PlansView));
      });

      testWidgets('workout screen', (t) async {
        await t.runAsync(() => log(DateTime(2026, 12, 8, 9), 50, [8, 8]));
        await pumpScreen(t, WorkoutScreen(planId: push));
        // The hero panel at the bottom, then everything on the screen.
        final panel = find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).color == Tokens.hero,
        );
        void check() {
          expectReadableCards(t, card: panel);
          expectReadableCards(t, card: find.byType(WorkoutScreen));
        }

        check(); // logging
        await t.tap(find.textContaining(RegExp('^Log ')));
        await settle(t);
        await t.tap(find.byKey(const Key('set-1-row')));
        await settle(t);
        check(); // editing, with Delete and Cancel
        await t.tap(find.text('Cancel'));
        await settle(t);
        for (var i = 0; i < 2; i++) {
          await t.tap(find.textContaining(RegExp('^Log ')));
          await settle(t);
        }
        expect(find.byKey(const Key('panel-total')), findsOneWidget);
        check(); // all sets logged
      });

      testWidgets('Progress and one exercise', (t) async {
        await t.runAsync(() async {
          await log(DateTime(2026, 12, 2, 9), 50, [8]);
          await log(DateTime(2026, 12, 9, 9), 55, [8]);
        });
        await pumpScreen(t, const ProgressView());
        expectReadableCards(t);
        expectReadableWords(t, find.byType(ProgressView));
        await t.tap(find.byKey(Key('hero-lift-${bench.id}')));
        await settle(t);
        expectReadableCards(t);
        expectReadableWords(t, find.byType(Scaffold).last);
      });

      testWidgets('History, this week and past weeks', (t) async {
        await t.runAsync(() async {
          await log(DateTime(2026, 11, 24, 9), 60, [8]);
          await log(DateTime(2026, 12, 1, 9), 50, [8]); // down
          await log(DateTime(2026, 12, 8, 9), 55, [8]); // up
          await log(DateTime(2026, 12, 15, 9), 55, [8]);
        });
        await pumpScreen(t, const HistoryView());
        expectReadableCards(t);

        // The newest session, which has one before it to compare with.
        await t.tap(find.textContaining('15 Dec'));
        await settle(t);
        expect(find.byKey(const Key('session-compare')), findsOneWidget);
        expectReadableCards(t);
        expectReadableWords(t, find.byType(SessionScreen));
      });

      for (final (name, first, second) in [
        ('up', 50.0, 55.0),
        ('down', 55.0, 50.0),
      ]) {
        testWidgets('Compare, $name', (t) async {
          final history = await t.runAsync(() async {
            await log(DateTime(2026, 12, 1, 9), first, [8]);
            await log(DateTime(2026, 12, 8, 9), second, [8]);
            return db.history();
          });
          await pumpScreen(
            t,
            CompareScreen(first: history![0], second: history[1], now: now),
          );
          expectReadableCards(t);
        });
      }

      testWidgets('Finished', (t) async {
        await pumpScreen(
          t,
          FinishedScreen(
            planName: 'Push',
            summary: summariseWorkout([
              (
                name: bench.name,
                last: const [SetLog(50, 8)],
                target: null,
                done: const [SetLog(55, 8)],
              ),
            ]),
          ),
        );
        expectReadableCards(t);
      });

      for (final (name, sessions, backup) in [
        ('never backed up', 1, null),
        ('backup due', 2, '2026-09-01T00:00:00.000'),
        ('backed up', 0, '2026-12-15T09:00:00.000'),
      ]) {
        testWidgets('Settings, $name', (t) async {
          await t.runAsync(() async {
            for (var i = 0; i < sessions; i++) {
              await log(DateTime(2026, 12, 2 + i, 9), 50, [8]);
            }
            if (backup != null) await db.putSetting('lastBackupAt', backup);
          });
          await pumpScreen(t, const SettingsScreen());
          // Its cards are not all hero-coloured, so every word is checked.
          expectReadableWords(t, find.byType(SettingsScreen));
        });
      }
    });
  }
}
