import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/plan_builder_screen.dart';
import 'package:tracker/ui/setup_screen.dart';

import 'support/app_font.dart';
import 'support/ready_plan_names.dart';
import 'support/widget_harness.dart';

/// Setup on its own: the welcome with the plans, then the two questions.
void main() {
  late AppDatabase db;

  setUpAll(loadAppFont);
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.seedCatalogueIfEmpty();
  });
  tearDown(() => db.close());

  Finder key(String k) => find.byKey(Key(k));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 2; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await t.pumpAndSettle();
    }
  }

  Future<void> pump(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1,
    Widget home = const SetupScreen(),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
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
          home: home,
        ),
      ),
    );
    await settle(t);
  }

  Future<void> tap(WidgetTester t, String k, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await t.ensureVisible(key(k));
      await t.pumpAndSettle();
      await t.tap(key(k));
      await t.pump();
    }
    await settle(t);
  }

  /// Past the welcome, on the first question.
  Future<void> pumpYou(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double text = 1,
    String plan = 'plan-ppl',
  }) async {
    await pump(t, size: size, text: text);
    await tap(t, plan);
  }

  /// The last button, on the second question.
  Future<void> finish(WidgetTester t) => tap(t, 'setup-next2');

  Finder editable(String k) => find.descendant(
    of: key(k),
    matching: find.byType(EditableText),
    matchRoot: true,
  );

  Future<void> type(WidgetTester t, String k, String value) async {
    await t.ensureVisible(key(k));
    await t.pumpAndSettle();
    await t.enterText(editable(k), value);
    await t.pump();
  }

  String typed(WidgetTester t, String k) =>
      t.widget<EditableText>(editable(k)).controller.text;

  String rule(WidgetTester t) => t.widget<Text>(key('setup-rule')).data!;

  Future<int?> saved(String k) async {
    final v = await db.setting(k);
    return v == null ? null : int.parse(v);
  }

  Future<AppPrefs> prefs(WidgetTester t) async {
    final c = ProviderContainer(
      overrides: [databaseProvider.overrideWith((ref) => db)],
    );
    addTearDown(c.dispose);
    return (await t.runAsync(() => c.read(prefsProvider.future)))!;
  }

  /// Every plan with its exercise names, in order.
  Future<Map<String, List<String>>> plans(WidgetTester t) async {
    return (await t.runAsync(
      () async => {
        for (final p in await db.allDayPlans())
          p.name: [for (final e in await db.exercisesOfPlan(p.id)) e.name],
      },
    ))!;
  }

  /// The names of the plans in the active split, null when there is none.
  Future<List<String?>?> activeDays(WidgetTester t) async {
    return t.runAsync<List<String?>?>(() async {
      final s = await db.activeSplit();
      if (s == null) return null;
      final names = {for (final p in await db.allDayPlans()) p.id: p.name};
      return [for (final d in await db.daysOfSplit(s.id)) names[d]];
    });
  }

  group('first screen, the welcome', () {
    testWidgets('welcomes, offers the plans in order and says how it works', (
      t,
    ) async {
      await pump(t);
      expect(find.text('Welcome to PlusOne'), findsOneWidget);
      expect(find.text('Beat last\ntime.'), findsOneWidget);
      expect(find.text('Pick your weekly split'), findsOneWidget);
      var above = 0.0;
      for (final (k, name) in [
        ('plan-fb', 'Full body'),
        ('plan-ppl', 'Push Pull Legs'),
        ('plan-ul', 'Upper Lower'),
        ('plan-own', 'Build my own'),
      ]) {
        expect(
          find.descendant(of: key(k), matching: find.text(name)),
          findsOneWidget,
        );
        expectTapTarget(t, key(k));
        expect(t.getTopLeft(key(k)).dy, greaterThan(above), reason: k);
        above = t.getTopLeft(key(k)).dy;
      }
      expect(find.text('How it works'), findsOneWidget);
      expect(find.textContaining('stay on this phone'), findsOneWidget);
      expect(key('setup-name'), findsNothing);
      expect(key('setup-back'), findsNothing);
    });

    testWidgets('a plan leads to the questions, and makes nothing yet', (
      t,
    ) async {
      await pumpYou(t, plan: 'plan-ul');
      expect(key('setup-name'), findsOneWidget);
      expect(await plans(t), isEmpty);
      expect((await prefs(t)).setupDone, isFalse);
    });

    testWidgets('Back returns, and another plan can be picked', (t) async {
      await pumpYou(t, plan: 'plan-ul');
      await tap(t, 'setup-back');
      await tap(t, 'plan-fb');
      await tap(t, 'setup-next');
      await finish(t);
      expect((await plans(t)).keys.toList(), fullBodyPlans.keys.toList());
    });
  });

  group('step 1, about you', () {
    testWidgets('asks for name, age and weight, with Next and Skip', (t) async {
      await pumpYou(t);
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.text('What should we call you?'), findsOneWidget);
      expect(find.textContaining('Saved on this phone'), findsOneWidget);
      for (final k in ['name', 'age', 'weight', 'next', 'skip', 'back']) {
        expect(key('setup-$k'), findsOneWidget, reason: k);
      }
      expect(key('setup-next2'), findsNothing);
      expect(typed(t, 'setup-name'), '');
      expect(typed(t, 'setup-age'), '');
      expect(typed(t, 'setup-weight'), '');
    });

    testWidgets('everything can be left empty', (t) async {
      await pumpYou(t);
      await tap(t, 'setup-next');
      await finish(t);
      final p = await prefs(t);
      expect((p.name, p.age, p.weightKg), ('', null, null));
      expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (8, 10, 3, 5));
      expect(p.setupDone, isTrue);
    });

    testWidgets('the answers are saved', (t) async {
      await pumpYou(t);
      await type(t, 'setup-name', 'Sid');
      await type(t, 'setup-age', '25');
      await type(t, 'setup-weight', '72.5');
      await tap(t, 'setup-next');
      await finish(t);
      final p = await prefs(t);
      expect((p.name, p.age, p.weightKg), ('Sid', 25, 72.5));
      expect(p.setupDone, isTrue);
    });

    testWidgets('a name holds 20 letters at most', (t) async {
      await pumpYou(t);
      await type(t, 'setup-name', 'A' * 30);
      await tap(t, 'setup-next');
      await finish(t);
      expect((await prefs(t)).name, 'A' * 20);
    });

    testWidgets('a name of spaces is no name', (t) async {
      await pumpYou(t);
      await type(t, 'setup-name', '   ');
      await tap(t, 'setup-next');
      await finish(t);
      expect((await prefs(t)).name, '');
    });

    for (final (age, weight) in [('13', '30'), ('99', '250')]) {
      testWidgets('age $age and $weight kg are allowed', (t) async {
        await pumpYou(t);
        await type(t, 'setup-age', age);
        await type(t, 'setup-weight', weight);
        await tap(t, 'setup-next');
        await finish(t);
        final p = await prefs(t);
        expect((p.age, p.weightKg), (int.parse(age), double.parse(weight)));
      });
    }

    // Out of range is never stored: whether Next refuses, or the value is
    // dropped or pulled to the limit.
    for (final (age, weight) in [('12', '29'), ('100', '251'), ('0', '0')]) {
      testWidgets('age $age and $weight kg are never saved', (t) async {
        await pumpYou(t);
        await type(t, 'setup-age', age);
        await type(t, 'setup-weight', weight);
        await tap(t, 'setup-next');
        if (key('setup-next2').evaluate().isNotEmpty) await finish(t);
        expect(t.takeException(), isNull);
        final p = await prefs(t);
        expect(p.age, anyOf(isNull, inInclusiveRange(13, 99)));
        expect(p.weightKg, anyOf(isNull, inInclusiveRange(30, 250)));
      });
    }

    testWidgets('Skip ends setup with the plan and the defaults', (t) async {
      await pumpYou(t, plan: 'plan-ul');
      await type(t, 'setup-name', 'Sid');
      await tap(t, 'setup-skip');
      final p = await prefs(t);
      expect((p.name, p.age, p.weightKg), ('', null, null));
      expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (8, 10, 3, 5));
      expect(p.setupDone, isTrue);
      expect((await plans(t)).keys.toList(), upperLowerPlans.keys.toList());
    });
  });

  group('step 2, your training', () {
    Future<void> pumpTraining(
      WidgetTester t, {
      String plan = 'plan-ppl',
    }) async {
      await pumpYou(t, plan: plan);
      await tap(t, 'setup-next');
    }

    Finder label(String text) =>
        find.descendant(of: key('setup-next2'), matching: find.text(text));

    testWidgets('has four steppers and the rule in words', (t) async {
      await pumpTraining(t);
      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(find.text('Your training'), findsOneWidget);
      for (final s in ['reps-low', 'reps-high', 'sets', 'goal']) {
        expectTapTarget(t, key('$s-minus'));
        expectTapTarget(t, key('$s-plus'));
      }
      expect(rule(t), contains('Do 3 sets of 10'));
      expect(rule(t), contains('weight goes up'));
      expect(rule(t), contains('again at 8'));
      expect(label('Start training'), findsOneWidget);
    });

    testWidgets('building your own changes the button', (t) async {
      await pumpTraining(t, plan: 'plan-own');
      expect(label('Build my plan'), findsOneWidget);
      expect(label('Start training'), findsNothing);
    });

    testWidgets('the rule changes as you tap', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-high-plus', 2);
      await tap(t, 'reps-low-minus', 2);
      await tap(t, 'sets-minus');
      expect(rule(t), contains('Do 2 sets of 12'));
      expect(rule(t), contains('again at 6'));
    });

    testWidgets('one set is not "1 sets"', (t) async {
      await pumpTraining(t);
      await tap(t, 'sets-minus', 2);
      expect(rule(t), contains('1 set of 10'));
    });

    testWidgets('what is chosen is saved', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-low-minus', 2);
      await tap(t, 'reps-high-plus', 2);
      await tap(t, 'sets-minus');
      await tap(t, 'goal-minus');
      await finish(t);
      final p = await prefs(t);
      expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (6, 12, 2, 4));
    });

    testWidgets('the lowest values: 1 rep, 1 set, 2 workouts', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-low-minus', 12);
      await tap(t, 'sets-minus', 6);
      await tap(t, 'goal-minus', 6);
      await finish(t);
      expect(await saved('repsLow'), 1);
      expect(await saved('repsHigh'), 10);
      expect(await saved('sets'), 1);
      expect(await saved('weeklyGoal'), 2);
    });

    testWidgets('the highest values: 30 reps, 8 sets, 7 workouts', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-high-plus', 24);
      await tap(t, 'sets-plus', 9);
      await tap(t, 'goal-plus', 5);
      await finish(t);
      expect(await saved('repsLow'), 8);
      expect(await saved('repsHigh'), 30);
      expect(await saved('sets'), 8);
      expect(await saved('weeklyGoal'), 7);
    });

    testWidgets('the low end never passes the high end', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-low-plus', 25);
      await finish(t);
      final p = await prefs(t);
      expect(p.repsLow, lessThanOrEqualTo(p.repsHigh));
      expect(p.repsHigh, lessThanOrEqualTo(30));
      expect(p.repsLow, greaterThanOrEqualTo(10));
    });

    testWidgets('the high end never passes under the low end', (t) async {
      await pumpTraining(t);
      await tap(t, 'reps-high-minus', 15);
      await finish(t);
      final p = await prefs(t);
      expect(p.repsLow, lessThanOrEqualTo(p.repsHigh));
      expect(p.repsLow, greaterThanOrEqualTo(1));
      expect(p.repsHigh, lessThanOrEqualTo(8));
    });

    testWidgets('Back keeps what was typed and chosen', (t) async {
      await pumpYou(t);
      await type(t, 'setup-name', 'Sid');
      await tap(t, 'setup-next');
      await tap(t, 'goal-minus');
      await tap(t, 'setup-back');
      expect(typed(t, 'setup-name'), 'Sid');
      await tap(t, 'setup-next');
      await finish(t);
      expect((await prefs(t)).weeklyGoal, 4);
    });

    testWidgets('a second tap on Start makes nothing twice', (t) async {
      await pumpTraining(t);
      await t.ensureVisible(key('setup-next2'));
      await t.pumpAndSettle();
      await t.tap(key('setup-next2'));
      await t.tap(key('setup-next2'), warnIfMissed: false);
      await settle(t);
      expect(t.takeException(), isNull);
      expect((await plans(t)).length, 3);
    });

    testWidgets('your own: no plans, and the plan builder opens', (t) async {
      await pumpTraining(t, plan: 'plan-own');
      await finish(t);
      expect(find.byType(PlanBuilderScreen), findsOneWidget);
      expect(await plans(t), isEmpty);
      expect(await activeDays(t), isNull);
      expect((await prefs(t)).setupDone, isTrue);
    });
  });

  group('the plans on their own', () {
    Future<void> pumpPlans(WidgetTester t) =>
        pump(t, home: const SetupScreen(startAtPlan: true));

    testWidgets('startAtPlan shows only the plans', (t) async {
      await pumpPlans(t);
      expect(find.text('Pick your plan'), findsOneWidget);
      expect(find.text('Welcome to PlusOne'), findsNothing);
      expect(find.text('How it works'), findsNothing);
      expect(key('setup-name'), findsNothing);
      for (final k in ['plan-ppl', 'plan-ul', 'plan-fb', 'plan-own']) {
        expect(key(k), findsOneWidget, reason: k);
        expectTapTarget(t, key(k));
      }
    });

    for (final (option, ready, split) in [
      ('plan-ppl', pplPlans, ['Push Day', 'Pull Day', 'Leg Day']),
      ('plan-ul', upperLowerPlans, ['Upper', 'Lower']),
      ('plan-fb', fullBodyPlans, null),
    ]) {
      testWidgets('$option makes its days, exercises and split', (t) async {
        await pumpPlans(t);
        await tap(t, option);
        expect(t.takeException(), isNull);
        final made = await plans(t);
        expect(made.keys.toList(), ready.keys.toList());
        for (final name in ready.keys) {
          expect(made[name], ready[name], reason: name);
        }
        expect(await activeDays(t), split);
        expect((await prefs(t)).setupDone, isTrue);
      });
    }

    testWidgets('a second tap on a plan makes nothing twice', (t) async {
      await pumpPlans(t);
      await t.tap(key('plan-ppl'));
      await t.tap(key('plan-ppl'), warnIfMissed: false);
      await settle(t);
      expect(t.takeException(), isNull);
      expect((await plans(t)).length, 3);
    });

    testWidgets('after deleting every plan, one can be picked again', (
      t,
    ) async {
      await pumpPlans(t);
      await tap(t, 'plan-ppl');
      await t.runAsync(() async {
        for (final p in await db.allDayPlans()) {
          await db.deletePlan(p.id);
        }
      });
      await t.pumpWidget(const SizedBox());
      await pumpPlans(t);
      await tap(t, 'plan-ppl');
      expect(t.takeException(), isNull);
      expect((await plans(t)).keys.toList(), pplPlans.keys.toList());
      expect(await activeDays(t), ['Push Day', 'Pull Day', 'Leg Day']);
    });

    testWidgets('your own: no plans, and the plan builder opens', (t) async {
      await pumpPlans(t);
      await tap(t, 'plan-own');
      expect(find.byType(PlanBuilderScreen), findsOneWidget);
      expect(await plans(t), isEmpty);
      expect(await activeDays(t), isNull);
      expect((await prefs(t)).setupDone, isTrue);
    });

    testWidgets('saved answers are kept', (t) async {
      await db.putSetting('name', 'Sid');
      await db.putSetting('sets', '2');
      await db.putSetting('weeklyGoal', '4');
      await pumpPlans(t);
      await tap(t, 'plan-ppl');
      final p = await prefs(t);
      expect((p.name, p.sets, p.weeklyGoal), ('Sid', 2, 4));
    });
  });

  testWidgets('it opens with the saved answers', (t) async {
    await db.putSetting('name', 'Sid');
    await db.putSetting('age', '25');
    await db.putSetting('weightKg', '72.5');
    await db.putSetting('repsLow', '6');
    await db.putSetting('repsHigh', '12');
    await db.putSetting('sets', '2');
    await db.putSetting('weeklyGoal', '4');
    await pumpYou(t);
    expect(typed(t, 'setup-name'), 'Sid');
    expect(typed(t, 'setup-age'), '25');
    expect(typed(t, 'setup-weight'), '72.5');
    await type(t, 'setup-age', '');
    await tap(t, 'setup-next');
    expect(rule(t), contains('Do 2 sets of 12'));
    expect(rule(t), contains('again at 6'));
    await finish(t);
    final p = await prefs(t);
    expect((p.name, p.age, p.weightKg), ('Sid', null, 72.5));
    expect((p.repsLow, p.repsHigh, p.sets, p.weeklyGoal), (6, 12, 2, 4));
  });

  /// Setup pushed over a page with an "open" button.
  Widget opener({bool startAtPlan = false}) => Builder(
    builder: (context) => TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SetupScreen(startAtPlan: startAtPlan),
        ),
      ),
      child: const Text('open'),
    ),
  );

  for (final startAtPlan in [false, true]) {
    testWidgets('pushed, it goes away when done ($startAtPlan)', (t) async {
      await pump(t, home: opener(startAtPlan: startAtPlan));
      await t.tap(find.text('open'));
      await settle(t);
      expect(find.byType(SetupScreen), findsOneWidget);
      await tap(t, 'plan-ppl');
      if (!startAtPlan) await tap(t, 'setup-skip');
      expect(find.byType(SetupScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });
  }

  testWidgets('pushed, leaving your own plan goes back, not to setup', (
    t,
  ) async {
    await pump(t, home: opener(startAtPlan: true));
    await t.tap(find.text('open'));
    await settle(t);
    await tap(t, 'plan-own');
    expect(find.byType(PlanBuilderScreen), findsOneWidget);
    Navigator.of(t.element(find.byType(PlanBuilderScreen))).pop();
    await settle(t);
    expect(find.byType(SetupScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets(
        'every step fits ${size.width.toInt()}×${size.height.toInt()} at $text',
        (t) async {
          Future<void> inside(List<String> keys) async {
            for (final k in keys) {
              await t.ensureVisible(key(k));
              await t.pumpAndSettle();
              expectInside(t, key(k), size);
            }
            expect(t.takeException(), isNull);
          }

          await db.putSetting('name', 'W' * 20);
          await pump(t, size: size, text: text);
          await inside(['plan-fb', 'plan-ppl', 'plan-ul', 'plan-own']);
          await tap(t, 'plan-ppl');
          await inside([
            'setup-back',
            'setup-name',
            'setup-age',
            'setup-weight',
            'setup-next',
            'setup-skip',
          ]);
          expectTapTarget(t, key('setup-next'));
          expectTapTarget(t, key('setup-skip'));
          await tap(t, 'setup-next');
          // The longest sentence.
          await tap(t, 'reps-high-plus', 20);
          await tap(t, 'sets-plus', 5);
          await inside([
            'reps-low-minus',
            'reps-low-plus',
            'reps-high-minus',
            'reps-high-plus',
            'sets-minus',
            'sets-plus',
            'goal-minus',
            'goal-plus',
            'setup-rule',
            'setup-next2',
          ]);
        },
      );
    }
  }

  testWidgets('Next can be reached with the keyboard up on a small phone', (
    t,
  ) async {
    await pumpYou(t, size: const Size(320, 568), text: 1.4);
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await t.pumpAndSettle();
    await type(t, 'setup-name', 'Sid');
    await tap(t, 'setup-next');
    expect(t.takeException(), isNull);
    expect(key('setup-next2'), findsOneWidget);
  });
}
