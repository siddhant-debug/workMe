import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/exercise_catalogue.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/muscle_views.dart';
import 'package:tracker/ui/widgets/body_diagram.dart';
import 'package:tracker/ui/widgets/muscle_zoom.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    setCustomMuscles({});
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t, {
    Size size = const Size(1200, 6000),
    double text = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.runAsync(() => db.seedCatalogueIfEmpty());
    await t.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWith((ref) => db)],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, app) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: app!,
          ),
          home: const MuscleGuideScreen(),
        ),
      ),
    );
    await settle(t);
  }

  Future<void> group(WidgetTester t, BodyPart p) async {
    final chip = find.byKey(Key('guide-group-${p.index}'), skipOffstage: false);
    final current = find.byKey(
      Key('guide-group-${p.index}-current'),
      skipOffstage: false,
    );
    if (current.evaluate().isNotEmpty) return;
    await t.ensureVisible(chip);
    await t.pumpAndSettle();
    await t.tap(chip);
    await t.pumpAndSettle();
  }

  Future<void> side(WidgetTester t, BodySide s) async {
    final chip = find.byKey(Key('guide-side-${s.name}'));
    if (chip.evaluate().isEmpty) return;
    await t.ensureVisible(chip);
    await t.tap(chip);
    await t.pumpAndSettle();
  }

  MuscleZoom zoom(WidgetTester t) =>
      t.widget<MuscleZoom>(find.byType(MuscleZoom));

  Future<void> choose(WidgetTester t, Muscle m) async {
    await group(t, m.part);
    await side(t, m.side);
    final label = find.byKey(Key('guide-chip-${m.name}'));
    await t.ensureVisible(label);
    await t.pumpAndSettle();
    await t.tap(label);
    await t.pumpAndSettle();
  }

  testWidgets('opens on the chest with its two muscles labelled', (t) async {
    await open(t);
    expect(zoom(t).part, BodyPart.chest);
    expect(zoom(t).selected, isNull);
    expect(find.byKey(const Key('guide-chip-upperChest')), findsOneWidget);
    expect(find.byKey(const Key('guide-chip-lowerChest')), findsOneWidget);
    expect(find.byKey(const Key('guide-chip-lats')), findsNothing);
  });

  testWidgets('every muscle can be reached and lights up', (t) async {
    await open(t);
    for (final m in Muscle.values) {
      await choose(t, m);
      expect(zoom(t).selected, m, reason: m.name);
      expect(zoom(t).side, m.side, reason: m.name);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('Front and Back only where a group has both', (t) async {
    await open(t);
    const both = [BodyPart.shoulders, BodyPart.arms, BodyPart.legs];
    for (final p in BodyPart.values) {
      await group(t, p);
      expect(
        find.byKey(const Key('guide-side-back')),
        both.contains(p) ? findsOneWidget : findsNothing,
        reason: p.label,
      );
    }
  });

  testWidgets('a second tap clears the choice', (t) async {
    await open(t);
    await choose(t, Muscle.upperChest);
    await choose(t, Muscle.upperChest);
    expect(zoom(t).selected, isNull);
  });

  testWidgets('tapping the muscle on the figure chooses it', (t) async {
    await open(t);
    await group(t, BodyPart.back);
    final box = find.byKey(const Key('guide-figure'));
    final at = zoomAnchor(
      BodyPart.back,
      BodySide.back,
      Muscle.lats,
      t.getSize(box),
    );
    await t.tapAt(t.getTopLeft(box) + at);
    await t.pumpAndSettle();
    expect(zoom(t).selected, Muscle.lats);
  });

  test('every line starts inside its own muscle', () {
    for (final m in Muscle.values) {
      // A box the size of the figure, so the points map straight back.
      const size = Size(1000, 1000);
      final at = zoomAnchor(m.part, m.side, m, size);
      final zero = zoomAnchor(m.part, m.side, m, Size.zero);
      expect(zero, Offset.zero);
      expect(at.dx.isFinite && at.dy.isFinite, isTrue, reason: m.name);
      expect(muscleShapes[m]!.contains(zoomPoint(m)), isTrue, reason: m.name);
    }
  });

  testWidgets('a swipe moves to the next group', (t) async {
    await open(t);
    await t.fling(find.byType(MuscleZoom), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(zoom(t).part, BodyPart.shoulders);
  });

  testWidgets('the card names the exercises, without weights', (t) async {
    await t.runAsync(() async {
      await db.seedCatalogueIfEmpty();
      await db.addCustomExercise(
        name: 'My pulldown',
        category: ExerciseCategory.pull,
        equipment: 'Cable',
        muscles: (primary: [Muscle.lats], secondary: []),
      );
    });
    await open(t);
    await choose(t, Muscle.lats);
    final card = find.byKey(const Key('guide-card'));
    Finder inCard(String s) =>
        find.descendant(of: card, matching: find.text(s));
    expect(inCard('Lats'), findsOneWidget);
    expect(inCard('Lat pulldown'), findsOneWidget);
    expect(inCard('My pulldown'), findsOneWidget);
    expect(inCard('Also helps in'), findsOneWidget);
    expect(inCard('Deadlift'), findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.textContaining('kg')),
      findsNothing,
    );
  });

  testWidgets('a muscle no exercise trains says so', (t) async {
    await open(t);
    await choose(t, Muscle.obliques);
    expect(find.text('No exercise for this muscle yet.'), findsOneWidget);
  });

  for (final size in const [Size(375, 667), Size(390, 844)]) {
    for (final text in const [1.0, 2.0]) {
      testWidgets('labels do not overlap at ${size.width} x$text', (t) async {
        await open(t, size: size, text: text);
        for (final p in BodyPart.values) {
          await group(t, p);
          for (final s in BodySide.values) {
            await side(t, s);
            final labels = [
              for (final m in Muscle.values)
                if (find
                    .byKey(Key('guide-chip-${m.name}'))
                    .evaluate()
                    .isNotEmpty)
                  t.getRect(find.byKey(Key('guide-chip-${m.name}'))),
            ];
            for (var i = 0; i < labels.length; i++) {
              expect(labels[i].height, greaterThanOrEqualTo(44));
              expect(labels[i].right, lessThanOrEqualTo(size.width));
              for (var j = i + 1; j < labels.length; j++) {
                expect(
                  labels[i].overlaps(labels[j]),
                  isFalse,
                  reason: '${p.label} ${s.name}: ${labels[i]} ${labels[j]}',
                );
              }
            }
          }
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
