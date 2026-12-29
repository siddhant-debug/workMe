import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/stats.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/today_view.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

/// The last five weeks under Today's weekday row.
void main() {
  // Wednesday 16 Dec 2026. The five weeks start on these Mondays:
  // 16 Nov, 23 Nov, 30 Nov, 7 Dec and 14 Dec (this week).
  final wednesday = DateTime(2026, 12, 16, 18);

  DateTime at(int month, int day, [int hour = 9]) =>
      DateTime(2026, month, day, hour);

  /// [n] sessions on days in a row from [monday].
  List<DateTime> days(DateTime monday, int n) => [
    for (var i = 0; i < n; i++)
      DateTime(monday.year, monday.month, monday.day + i, 9),
  ];

  group('recentWeeks', () {
    test('no sessions: five empty weeks', () {
      expect(recentWeeks(const [], wednesday, goal: 2), [
        false,
        false,
        false,
        false,
        false,
      ]);
    });

    test('oldest first, this week last', () {
      final dates = [
        ...days(at(11, 16), 2), // reached
        ...days(at(11, 23), 1), // short
        ...days(at(12, 7), 3), // passed
      ];
      expect(recentWeeks(dates, wednesday, goal: 2), [
        true,
        false,
        false,
        true,
        false,
      ]);
    });

    test('this week before and after the goal', () {
      expect(recentWeeks(days(at(12, 14), 1), wednesday, goal: 2).last, false);
      expect(recentWeeks(days(at(12, 14), 2), wednesday, goal: 2).last, true);
    });

    test('a week runs from Monday to Sunday', () {
      // Sunday 6 Dec and Monday 7 Dec are in different weeks.
      final dates = [at(12, 6, 23), at(12, 7, 0)];
      expect(recentWeeks(dates, wednesday, goal: 2), everyElement(false));
      expect(recentWeeks(dates, wednesday, goal: 1), [
        false,
        false,
        true,
        true,
        false,
      ]);
    });

    test('two sessions on one day both count, as in the streak', () {
      final dates = [at(12, 14, 8), at(12, 14, 20)];
      expect(recentWeeks(dates, wednesday, goal: 2).last, true);
      expect(weekStreak(dates, wednesday, goal: 2), 1);
    });

    test('weeks before the five are left out', () {
      expect(
        recentWeeks(days(at(11, 9), 5), wednesday, goal: 2),
        everyElement(false),
      );
    });

    test('the goal defaults to 5', () {
      final dates = [...days(at(12, 7), 5), ...days(at(12, 14), 4)];
      expect(recentWeeks(dates, wednesday), [false, false, false, true, false]);
    });

    test('across a year boundary', () {
      // Wednesday 6 Jan 2027. The week of 28 Dec ends on 3 Jan.
      final dates = [at(12, 31), DateTime(2027, 1, 1, 9), ...days(at(12, 14), 2)];
      expect(recentWeeks(dates, DateTime(2027, 1, 6, 18), goal: 2), [
        false,
        true,
        false,
        true,
        false,
      ]);
    });
  });

  group('Today', () {
    late AppDatabase db;
    late int exercise;
    late DateTime now;
    int? push;

    setUpAll(loadAppFont);
    setUp(() async {
      now = wednesday;
      push = null;
      db = AppDatabase(NativeDatabase.memory());
      await db.seedCatalogueIfEmpty();
      exercise = (await db.catalogue()).first.id;
    });
    tearDown(() => db.close());

    Future<int> plan() async =>
        push ??= await db.createPlan('Push', [exercise]);

    Future<void> sessions(List<DateTime> dates) async {
      final id = await plan();
      for (final d in dates) {
        final w = await db.startWorkout(id, d);
        await db.logSet(w, exercise, 40, 10, d);
      }
    }

    Future<void> goalOf(int n) => db.putSetting('weeklyGoal', '$n');

    Future<void> settle(WidgetTester t) async {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 80)),
      );
      await t.pumpAndSettle();
    }

    Future<void> pump(
      WidgetTester t, {
      Size size = const Size(390, 2400),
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
            home: Scaffold(body: TodayView(onStart: () {})),
          ),
        ),
      );
      await settle(t);
    }

    Finder key(String k) => find.byKey(Key(k));
    final chain = find.byKey(const Key('week-chain'));
    Finder link(int i) => key('week-link-$i');

    /// Link [i] is the one a screen reader reads as [label].
    void expectLink(WidgetTester t, int i, String label) {
      final said = find.bySemanticsLabel(label);
      expect(said, findsOneWidget, reason: label);
      expect(
        t.getRect(link(i)).inflate(1).contains(t.getCenter(said)),
        isTrue,
        reason: 'link $i is "$label"',
      );
    }

    /// The text [label] is under link [i].
    void expectUnder(WidgetTester t, int i, String label) {
      final words = find.descendant(of: chain, matching: find.text(label));
      expect(words, findsOneWidget, reason: label);
      expect(
        t.getCenter(words).dx,
        moreOrLessEquals(t.getCenter(link(i)).dx, epsilon: 6),
        reason: label,
      );
      expect(
        t.getCenter(words).dy,
        greaterThan(t.getCenter(link(i)).dy),
        reason: label,
      );
    }

    const labels = ['16 Nov', '23 Nov', '30 Nov', '7 Dec', 'now'];

    testWidgets('five links, oldest first, each with its Monday', (t) async {
      await t.runAsync(() => sessions([at(11, 2)]));
      await pump(t);
      expect(chain, findsOneWidget);
      for (var i = 0; i < 5; i++) {
        expect(find.descendant(of: chain, matching: link(i)), findsOneWidget);
        expectUnder(t, i, labels[i]);
        if (i > 0) {
          expect(
            t.getCenter(link(i)).dx,
            greaterThan(t.getCenter(link(i - 1)).dx),
          );
        }
      }
      expect(link(5), findsNothing);
    });

    testWidgets('sits directly under the weekday row', (t) async {
      await t.runAsync(() => sessions([at(12, 10)]));
      await pump(t);
      final row = t.getRect(key('week-row'));
      final panel = t.getRect(chain);
      expect(panel.top, greaterThanOrEqualTo(row.bottom));
      expect(panel.top - row.bottom, lessThan(40));
      expect(panel.bottom, lessThan(t.getRect(key('today-title')).top));
      // Nothing comes between, not even the backup note.
      expect(
        t.getRect(key('backup-note')).top,
        greaterThanOrEqualTo(panel.bottom),
      );
    });

    testWidgets('filled and empty weeks', (t) async {
      await goalOf(2);
      await t.runAsync(
        () => sessions([
          ...days(at(11, 16), 2),
          ...days(at(11, 23), 1),
          ...days(at(12, 7), 3),
        ]),
      );
      await pump(t);
      expectLink(t, 0, 'Week of 16 Nov, goal reached');
      expectLink(t, 1, 'Week of 23 Nov, goal not reached');
      expectLink(t, 2, 'Week of 30 Nov, goal not reached');
      expectLink(t, 3, 'Week of 7 Dec, goal reached');
      expectLink(t, 4, 'This week, goal not reached yet');
    });

    testWidgets('this week before the goal', (t) async {
      await goalOf(2);
      await t.runAsync(() => sessions([at(12, 14)]));
      await pump(t);
      expectLink(t, 4, 'This week, goal not reached yet');
      expect(find.bySemanticsLabel('This week, goal reached'), findsNothing);
    });

    testWidgets('this week after the goal', (t) async {
      await goalOf(2);
      await t.runAsync(() => sessions(days(at(12, 14), 2)));
      await pump(t);
      expectLink(t, 4, 'This week, goal reached');
      expect(
        find.bySemanticsLabel('This week, goal not reached yet'),
        findsNothing,
      );
      expect(find.text('1 week in a row'), findsOneWidget);
    });

    testWidgets('no streak: what starts one, and no days', (t) async {
      await t.runAsync(() => sessions([at(12, 14)]));
      await pump(t);
      final words = find.text('5 workouts this week starts a streak');
      expect(words, findsOneWidget);
      expect(
        t.getRect(words).bottom,
        lessThanOrEqualTo(t.getRect(link(0)).top),
      );
      expect(
        t.getRect(words).top,
        greaterThanOrEqualTo(t.getRect(key('week-row')).bottom),
      );
      expect(find.textContaining('in a row'), findsNothing);
      expect(find.textContaining('days trained'), findsNothing);
      expect(find.textContaining('day trained'), findsNothing);
      expect(find.textContaining('week streak'), findsNothing);
    });

    testWidgets('a streak is written above the chain, not in the header', (
      t,
    ) async {
      await db.putSetting('name', 'Sid');
      await goalOf(2);
      await t.runAsync(
        () => sessions([...days(at(11, 30), 2), ...days(at(12, 7), 2)]),
      );
      await pump(t);
      expect(find.text('Hi Sid'), findsOneWidget);
      expect(find.text('Wednesday, 16 December'), findsOneWidget);
      for (final s in ['2 weeks in a row', '4 days trained']) {
        final words = find.text(s);
        expect(words, findsOneWidget);
        expect(
          t.getRect(words).top,
          greaterThanOrEqualTo(t.getRect(key('week-row')).bottom),
          reason: s,
        );
        expect(
          t.getRect(words).bottom,
          lessThanOrEqualTo(t.getRect(link(0)).top),
          reason: s,
        );
      }
      expect(find.textContaining('week streak'), findsNothing);
      expect(find.textContaining('starts a streak'), findsNothing);
    });

    testWidgets('one week and one day are singular', (t) async {
      await goalOf(2);
      // Both on the same day.
      await t.runAsync(() => sessions([at(12, 7, 8), at(12, 7, 20)]));
      await pump(t);
      expect(find.text('1 week in a row'), findsOneWidget);
      expect(find.text('1 day trained'), findsOneWidget);
    });

    testWidgets('a changed goal changes the chain', (t) async {
      await t.runAsync(() => sessions(days(at(12, 7), 3)));
      await pump(t);
      expectLink(t, 3, 'Week of 7 Dec, goal not reached');
      expect(
        find.text('5 workouts this week starts a streak'),
        findsOneWidget,
      );

      await t.pumpWidget(const SizedBox());
      await goalOf(3);
      await pump(t);
      expectLink(t, 3, 'Week of 7 Dec, goal reached');
      expect(find.text('1 week in a row'), findsOneWidget);
      expect(find.text('3 days trained'), findsOneWidget);
      expect(find.textContaining('starts a streak'), findsNothing);
    });

    testWidgets('across a year boundary', (t) async {
      now = DateTime(2027, 1, 6, 18);
      await goalOf(2);
      await t.runAsync(
        () => sessions([at(12, 31), DateTime(2027, 1, 1, 9)]),
      );
      await pump(t);
      const mondays = ['7 Dec', '14 Dec', '21 Dec', '28 Dec', 'now'];
      for (var i = 0; i < 5; i++) {
        expectUnder(t, i, mondays[i]);
      }
      expectLink(t, 2, 'Week of 21 Dec, goal not reached');
      expectLink(t, 3, 'Week of 28 Dec, goal reached');
      expectLink(t, 4, 'This week, goal not reached yet');
      expect(find.text('1 week in a row'), findsOneWidget);
      expect(find.text('2 days trained'), findsOneWidget);
    });

    testWidgets('a rest day shows the chain too', (t) async {
      await goalOf(2);
      await t.runAsync(() async {
        final upper = await plan();
        final lower = await db.createPlan('Lower', [exercise]);
        await db.saveSplit(name: 'UL', days: [upper, null, null, lower]);
        await sessions([...days(at(12, 7), 2), at(12, 15)]);
      });
      await pump(t);
      expect(t.widget<Text>(key('today-title')).data, 'Rest');
      expect(chain, findsOneWidget);
      expectLink(t, 3, 'Week of 7 Dec, goal reached');
      expectLink(t, 4, 'This week, goal not reached yet');
      expect(find.text('1 week in a row'), findsOneWidget);
      expect(find.text('3 days trained'), findsOneWidget);
    });

    testWidgets('not on the first day', (t) async {
      await t.runAsync(plan);
      await pump(t);
      expect(key('today-first'), findsOneWidget);
      expect(chain, findsNothing);
      expect(link(4), findsNothing);
      expect(find.textContaining('starts a streak'), findsNothing);
    });

    testWidgets('not without a plan, even with sessions', (t) async {
      await t.runAsync(() async {
        await sessions([at(12, 10)]);
        await db.customStatement('DELETE FROM day_plan_exercises');
        await db.customStatement('DELETE FROM day_plans');
      });
      await pump(t);
      expect(key('today-no-plan'), findsOneWidget);
      expect(chain, findsNothing);
      expect(link(4), findsNothing);
      expect(find.textContaining('starts a streak'), findsNothing);
    });

    test('TodayStats carries the recent weeks, for the saved goal', () async {
      await goalOf(2);
      await sessions([...days(at(11, 16), 2), at(12, 14)]);
      final c = ProviderContainer(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          clockProvider.overrideWithValue(() => now),
        ],
      );
      addTearDown(c.dispose);
      c.listen(todayStatsProvider, (_, _) {});
      final stats = await c.read(todayStatsProvider.future);
      expect(stats.recentWeeks, [true, false, false, false, false]);
    });

    for (final size in phones) {
      for (final text in textScales) {
        for (final streak in [false, true]) {
          testWidgets('${streak ? 'a long streak' : 'no streak'} fits '
              '${size.width.toInt()}×${size.height.toInt()} at $text', (
            t,
          ) async {
            await db.putSetting('name', 'W' * 20);
            await goalOf(7);
            await t.runAsync(() async {
              if (streak) {
                // Twenty full weeks before this one.
                for (var w = 1; w <= 20; w++) {
                  await sessions(days(DateTime(2026, 12, 14 - 7 * w), 7));
                }
              } else {
                await sessions([at(12, 10)]);
              }
            });
            await pump(t, size: size, text: text);
            expect(t.takeException(), isNull);
            await t.ensureVisible(chain);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            expectInside(t, chain, size);
            for (var i = 0; i < 5; i++) {
              expectInside(t, link(i), size);
            }
            Rect? before;
            for (final label in labels) {
              final words = find.descendant(
                of: chain,
                matching: find.text(label),
              );
              expect(words, findsOneWidget);
              expectInside(t, words, size);
              final rect = t.getRect(words);
              if (before != null) {
                expect(rect.left, greaterThanOrEqualTo(before.right));
              }
              before = rect;
            }
            for (final s
                in streak
                    ? ['20 weeks in a row', '140 days trained']
                    : ['7 workouts this week starts a streak']) {
              expect(find.text(s), findsOneWidget);
              expectInside(t, find.text(s), size);
            }
          });
        }
      }
    }
  });
}
