import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/plans_view.dart';
import 'package:tracker/ui/widgets/body_diagram.dart';

void main() {
  late AppDatabase db;
  late Exercise bench;
  late Exercise preacher;

  final now = DateTime(2026, 12, 16, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
    final all = await db.catalogue();
    bench = all.firstWhere((e) => e.name == 'Barbell bench press');
    preacher = all.firstWhere((e) => e.name == 'Preacher curl');
    await db.createPlan('Mixed', [bench.id, preacher.id]);
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(1200, 8000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: MaterialApp(theme: buildTheme(), home: Scaffold(body: home)),
      ),
    );
    await settle(t);
  }

  Future<void> pumpOpened(WidgetTester t) async {
    await pump(t, const PlansView());
    await t.tap(find.text('Show exercises'));
    await t.pumpAndSettle();
  }

  group('plan card', () {
    testWidgets('each exercise says which muscles it works', (t) async {
      await pumpOpened(t);
      expect(find.text('Barbell bench press'), findsOneWidget);
      expect(find.text('Upper chest, lower chest'), findsOneWidget);
      expect(find.text('Biceps (short head)'), findsOneWidget);
    });

    testWidgets('the info button shows the body diagram and the lists', (
      t,
    ) async {
      await pumpOpened(t);
      await t.tap(find.byTooltip('Muscles for Barbell bench press'));
      await t.pumpAndSettle();
      expect(find.byType(BodyDiagram), findsOneWidget);
      expect(find.text('Main muscles'), findsOneWidget);
      expect(find.text('Helping muscles'), findsOneWidget);
      expect(find.text('Triceps (long head)'), findsOneWidget);
      expect(find.text('Front delts'), findsOneWidget);
    });

    testWidgets('the sheet highlights only that exercise', (t) async {
      await pumpOpened(t);
      await t.tap(find.byTooltip('Muscles for Preacher curl'));
      await t.pumpAndSettle();
      final d = t.widget<BodyDiagram>(find.byType(BodyDiagram));
      expect(d.primary, [Muscle.bicepsShort]);
      expect(d.secondary, [Muscle.brachialis]);
    });
  });

  group('muscle guide', () {
    testWidgets('opens from the plans tab and names every body part', (
      t,
    ) async {
      await pump(t, const PlansView());
      await t.scrollUntilVisible(find.text('Muscle guide'), 200);
      await t.tap(find.text('Muscle guide'));
      await t.pumpAndSettle();
      expect(find.byType(BodyDiagram), findsOneWidget);
      for (final p in BodyPart.values) {
        expect(find.text(p.label.toUpperCase()), findsOneWidget);
      }
    });

    testWidgets('tapping a muscle highlights it on the figure', (t) async {
      await pump(t, const PlansView());
      await t.scrollUntilVisible(find.text('Muscle guide'), 200);
      await t.tap(find.text('Muscle guide'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('guide-chip-tricepsLong')));
      await t.pumpAndSettle();
      final d = t.widget<BodyDiagram>(find.byType(BodyDiagram));
      expect(d.primary, [Muscle.tricepsLong]);
      expect(
        t.widget<Text>(find.byKey(const Key('guide-selected'))).data,
        'Triceps (long head)',
      );
      // Tapping it again clears the highlight.
      await t.tap(find.byKey(const Key('guide-chip-tricepsLong')));
      await t.pumpAndSettle();
      expect(t.widget<BodyDiagram>(find.byType(BodyDiagram)).primary, isEmpty);
    });
  });

  group('plan builder', () {
    testWidgets('catalogue rows show the muscles, with an info button', (
      t,
    ) async {
      await pump(t, const PlanBuilderScreen());
      expect(find.text('Upper chest, lower chest · Barbell'), findsWidgets);
      await t.tap(find.byTooltip('Muscles for Barbell bench press'));
      await t.pumpAndSettle();
      expect(find.byType(BodyDiagram), findsOneWidget);
    });
  });
}
