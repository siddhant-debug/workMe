import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/setup_screen.dart';
import 'package:tracker/ui/splash_screen.dart';
import 'package:tracker/ui/widgets/floating_tab_bar.dart';

import 'support/app_font.dart';

/// The animated loading screen.
void main() {
  late AppDatabase db;

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    await db.putSetting('setupDone', 'on');
  });
  tearDown(() {
    Tokens.use('ultraviolet');
    return db.close();
  });

  final splash = find.byType(SplashScreen);

  /// The app, a tenth of a second or so after it starts.
  Future<void> start(
    WidgetTester t, {
    bool timers = true,
    bool? enabled,
    Size size = const Size(390, 844),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          timersEnabledProvider.overrideWithValue(timers),
          if (enabled != null)
            splashEnabledProvider.overrideWithValue(enabled),
        ],
        child: const TrackerApp(),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  /// Well past the splash.
  Future<void> end(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 500));
    }
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await t.pumpAndSettle();
  }

  test('it is on unless the timers are off', () {
    final on = ProviderContainer();
    addTearDown(on.dispose);
    expect(on.read(splashEnabledProvider), isTrue);
  });

  testWidgets('it shows for about a second, then the app', (t) async {
    await start(t);
    expect(splash, findsOneWidget);
    await t.pump(const Duration(milliseconds: 400));
    expect(splash, findsOneWidget);
    for (final text in ['PlusOne', '+1', 'One more rep than last time.']) {
      expect(
        find.descendant(of: splash, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    await end(t);
    expect(splash, findsNothing);
    expect(find.byType(FloatingTabBar), findsOneWidget);
  });

  testWidgets('before setup on a fresh install', (t) async {
    await db.putSetting('setupDone', 'off');
    await start(t);
    expect(splash, findsOneWidget);
    await end(t);
    expect(splash, findsNothing);
    expect(find.byType(SetupScreen), findsOneWidget);
  });

  testWidgets('not with the timers off', (t) async {
    await start(t, timers: false);
    expect(splash, findsNothing);
    await end(t);
  });

  testWidgets('not when it is turned off', (t) async {
    await start(t, enabled: false);
    expect(splash, findsNothing);
    await end(t);
  });

  testWidgets('not with Reduce Motion', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await start(t);
    expect(splash, findsNothing);
    await end(t);
    expect(find.byType(FloatingTabBar), findsOneWidget);
  });

  Color? fillOf(Widget w) => switch (w) {
    ColoredBox() => w.color,
    DecoratedBox(decoration: final BoxDecoration d) => d.color,
    Material() => w.color,
    Scaffold() => w.backgroundColor,
    _ => null,
  };

  for (final palette in Tokens.palettes) {
    testWidgets('it takes the colours of ${palette.id}', (t) async {
      await db.putSetting('theme', palette.id);
      await start(t);
      await t.pump(const Duration(milliseconds: 400));
      expect(Tokens.palette.id, palette.id);
      final fills = [
        for (final w in t.widgetList(
          // byType matches exact types only, so it would find none.
          find.descendant(
            of: splash,
            matching: find.byWidgetPredicate((_) => true),
          ),
        ))
          fillOf(w),
      ];
      expect(fills, contains(palette.hero), reason: 'background');
      expect(fills, contains(palette.heroAccent), reason: 'the +1 block');

      Color colourOf(String text) => t
          .widget<RichText>(
            find.descendant(
              of: find.descendant(of: splash, matching: find.text(text)),
              matching: find.byType(RichText),
            ),
          )
          .text
          .style!
          .color!;

      expect(colourOf('+1'), palette.hero);
      for (final text in ['PlusOne', 'One more rep than last time.']) {
        expect(
          Tokens.contrast(
            Color.alphaBlend(colourOf(text), palette.hero),
            palette.hero,
          ),
          greaterThanOrEqualTo(4.5),
          reason: text,
        );
      }
      expect(
        Tokens.contrast(colourOf('+1'), palette.heroAccent),
        greaterThanOrEqualTo(3),
      );
      await end(t);
    });
  }

  testWidgets('it fits the smallest iPhone', (t) async {
    await start(t, size: const Size(320, 568));
    await t.pump(const Duration(milliseconds: 600));
    expect(t.takeException(), isNull);
    await end(t);
  });
}
