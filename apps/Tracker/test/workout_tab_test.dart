import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plans_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  late AppDatabase db;
  late List<Exercise> ex;

  // Wednesday 16 Dec 2026.
  final now = DateTime(2026, 12, 16, 18);

  setUpAll(loadAppFont);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    ex = (await db.catalogue()).take(3).toList();
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1.0,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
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
          home: const Scaffold(body: PlansView()),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await t.pumpAndSettle();
    await settle(t);
  }

  Future<void> tab(WidgetTester t, String name) =>
      tap(t, find.byKey(Key('workout-tab-$name')));

  /// [matching] on the card of the followed split.
  Finder inFollowed(Finder matching) => find.descendant(
    of: find.byKey(const Key('followed-split')),
    matching: matching,
  );

  Future<int> plan(String name) => db.createPlan(name, [ex[0].id, ex[1].id]);

  /// 'Alpha' is followed, 'Beta' is not.
  Future<void> twoSplits(WidgetTester t) => t.runAsync(() async {
    final p = await plan('Push');
    final a = await db.saveSplit(name: 'Alpha', days: [p, null]);
    await db.saveSplit(name: 'Beta', days: [p]);
    await db.setActiveSplit(a);
  });

  Future<String?> followed(WidgetTester t) async =>
      (await t.runAsync(() => db.activeSplit()))?.name;

  group('splits', () {
    testWidgets('the followed one is the hero, the others have Follow', (
      t,
    ) async {
      await twoSplits(t);
      await pump(t);
      expect(find.text('Pick a split'), findsNothing);
      await tab(t, 'splits');
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      expect(inFollowed(find.text('Alpha')), findsOneWidget);
      expect(inFollowed(find.text('Follow')), findsNothing);
      expect(find.text('Pick a split'), findsNothing);
    });

    testWidgets('Follow moves a split into the hero', (t) async {
      final semantics = t.ensureSemantics();
      await twoSplits(t);
      await pump(t);
      await tab(t, 'splits');
      await tap(t, find.text('Follow'));
      expect(await followed(t), 'Beta');
      expect(inFollowed(find.text('Beta')), findsOneWidget);
      // Alpha is now the one that can be followed, with its days.
      expect(inFollowed(find.text('Alpha')), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      expect(find.bySemanticsLabel('Day 2, Rest'), findsOneWidget);
      expect(inFollowed(find.bySemanticsLabel('Day 2, Rest')), findsNothing);
      semantics.dispose();
    });

    for (final name in ['Alpha', 'Beta']) {
      testWidgets('$name can be edited from its menu', (t) async {
        await twoSplits(t);
        await pump(t);
        await tab(t, 'splits');
        await tap(t, find.byTooltip('Options for $name'));
        await tap(t, find.text('Edit'));
        expect(
          t
              .widget<TextField>(find.byKey(const Key('splitName')))
              .controller!
              .text,
          name,
        );
      });

      testWidgets('$name can be deleted from its menu', (t) async {
        await twoSplits(t);
        await pump(t);
        await tab(t, 'splits');
        await tap(t, find.byTooltip('Options for $name'));
        await tap(t, find.text('Delete'));
        expect(find.text('Delete $name?'), findsOneWidget);
        await tap(t, find.text('Delete split'));
        final left = (await t.runAsync(() => db.allSplits()))!;
        expect(left.map((s) => s.name), isNot(contains(name)));
        expect(find.text(name), findsNothing);
      });
    }

    testWidgets('with none followed it asks to pick one', (t) async {
      await t.runAsync(() => plan('Push'));
      await pump(t);
      expect(find.text('Pick a split'), findsOneWidget);
      expect(find.text('Following'), findsNothing);
      expect(find.text('Follow'), findsNothing);
      await tab(t, 'splits');
      expect(find.text('Following'), findsNothing);
      expect(find.text('Follow'), findsNothing);
    });
  });

  group('new cards', () {
    testWidgets('New plan and New split open the builders', (t) async {
      await t.runAsync(() => plan('Push'));
      await pump(t);
      await tab(t, 'plans');
      await tap(t, find.byKey(const Key('new-plan')));
      expect(find.byKey(const Key('planName')), findsOneWidget);
      t.state<NavigatorState>(find.byType(Navigator)).pop();
      await t.pumpAndSettle();
      await settle(t);
      await tab(t, 'splits');
      await tap(t, find.byKey(const Key('new-split')));
      expect(find.byKey(const Key('splitName')), findsOneWidget);
    });

    testWidgets('with no plans it offers only a new plan', (t) async {
      await pump(t);
      expect(
        find.text('Build one from the exercise catalogue.'),
        findsOneWidget,
      );
      expect(find.text('Pick a split'), findsNothing);
      expect(find.byKey(const Key('new-plan')), findsOneWidget);
      expect(find.byKey(const Key('new-split')), findsNothing);
      expect(find.text('New split'), findsNothing);
      await tap(t, find.byKey(const Key('new-plan')));
      expect(find.byKey(const Key('planName')), findsOneWidget);
    });
  });

  testWidgets('tapping the empty part of a plan row starts it', (t) async {
    await t.runAsync(() => plan('Push'));
    await pump(t);
    await tab(t, 'plans');
    final count = t.getRect(find.text('2 exercises · never trained'));
    await t.tapAt(Offset(count.right + 8, count.center.dy));
    await t.pumpAndSettle();
    await settle(t);
    expect(find.text('Exercise 1 of 2'), findsOneWidget);
  });

  group('layout', () {
    for (final size in phones) {
      for (final text in textScalesOn(size)) {
        testWidgets(
          'long names and a 9-day split fit ${size.width.toInt()}×'
          '${size.height.toInt()} at $text',
          (t) async {
            const other = 'A second split with a name of forty char';
            await t.runAsync(() async {
              final p = await plan(longName);
              final days = [p, null, p, p, null, p, p, null, p];
              final a = await db.saveSplit(name: longName, days: days);
              await db.saveSplit(name: other, days: days);
              await db.setActiveSplit(a);
            });
            await pump(t, size: size, text: text);
            expect(t.takeException(), isNull);
            expectInside(t, find.byTooltip('Muscle guide'), size);
            expectTapTarget(t, find.byTooltip('Muscle guide'));
            await tab(t, 'splits');
            expect(t.takeException(), isNull);
            expectInside(t, find.byKey(const Key('new-split')), size);
            expectInside(t, find.byTooltip('Options for $longName').first, size);
            await tab(t, 'plans');

            final list = find.byType(Scrollable).first;
            await t.scrollUntilVisible(
              find.byTooltip('Start $longName'),
              150,
              scrollable: list,
            );
            expectInside(t, find.byTooltip('Start $longName'), size);
            expectTapTarget(t, find.byTooltip('Start $longName'));
            expect(t.takeException(), isNull);
          },
        );
      }
    }
  });
}
