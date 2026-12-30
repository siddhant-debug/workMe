import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/logic/split.dart';

void main() {
  // Plan ids; null is a rest day.
  const upper = 1, lower = 2, legs = 3, push = 4;
  DateTime dec(int d, [int h = 9]) => DateTime(2026, 12, d, h);
  PlanSession s(int plan, int day) => (planId: plan, date: dec(day));

  test('daysSincePlan counts back over rest days and around the end', () {
    expect(daysSincePlan([upper, lower], 1), 1);
    expect(daysSincePlan([upper, null, lower], 2), 2);
    expect(daysSincePlan([upper, null, lower, null, null], 0), 3);
    expect(daysSincePlan([upper, null, null], 0), 3);
    expect(daysSincePlan([upper], 0), 1);
  });

  group('nextInSplit', () {
    test('no plan day at all gives nothing', () {
      expect(nextInSplit([], [], dec(1)), isNull);
      expect(nextInSplit([null, null], [], dec(1)), isNull);
    });

    test('with no history it starts at the first plan day', () {
      final n = nextInSplit([null, upper, lower], [], dec(1))!;
      expect((n.current, n.upNext, n.rest), (1, 1, false));
    });

    test('a repeated plan follows its own place, not the oldest plan', () {
      const days = [upper, lower, upper, legs];
      int next(List<PlanSession> h) => nextInSplit(days, h, dec(20))!.upNext;
      expect(next([s(upper, 1)]), 1);
      expect(next([s(upper, 1), s(lower, 2)]), 2);
      expect(next([s(upper, 1), s(lower, 2), s(upper, 3)]), 3);
      expect(next([s(upper, 1), s(lower, 2), s(upper, 3), s(legs, 4)]), 0);
    });

    test('training another day of the split continues from there', () {
      final n = nextInSplit([upper, lower, legs, push], [s(legs, 1)], dec(2))!;
      expect(n.upNext, 3);
    });

    test('a plan that is not in the split is ignored', () {
      final n = nextInSplit([upper, lower], [s(upper, 1), s(push, 2)], dec(3))!;
      expect(n.upNext, 1);
    });

    test('missed days do not move the split', () {
      final n = nextInSplit([upper, lower], [s(upper, 1)], dec(25))!;
      expect((n.upNext, n.rest), (1, false));
    });

    test('rest days pass one calendar day each', () {
      const days = [upper, lower, null, null, legs];
      final h = [s(upper, 1), s(lower, 2)];
      SplitNext on(int d) => nextInSplit(days, h, dec(d, 1))!;
      // The day of the session: rest comes next.
      expect((on(2).current, on(2).rest, on(2).trainedToday), (2, true, true));
      expect((on(3).current, on(3).rest, on(3).trainedToday), (2, true, false));
      expect((on(4).current, on(4).rest), (3, true));
      expect((on(5).current, on(5).rest), (4, false));
      expect((on(9).current, on(9).rest), (4, false));
      expect(on(3).upNext, 4);
    });

    test('a split of seven days starts again each Monday', () {
      // 28 Dec 2026 is a Monday.
      const week = [push, upper, legs, push, upper, legs, null];
      final last = [s(push, 21), s(upper, 22), s(legs, 23)];
      final monday = nextInSplit(week, last, dec(28))!;
      expect((monday.current, monday.upNext, monday.rest), (0, 0, false));
      // Inside the week it carries on as before, missed days waiting.
      final later = nextInSplit(week, [...last, s(push, 28)], dec(30))!;
      expect(later.upNext, 1);
      // A rest day does not carry over a Monday.
      final sunday = nextInSplit(week, [
        for (final (i, p) in week.take(6).indexed) s(p!, 21 + i),
      ], dec(27))!;
      expect((sunday.current, sunday.rest), (6, true));
    });

    test('a split of another length carries on over a Monday', () {
      final n = nextInSplit([upper, lower, legs], [s(upper, 27)], dec(28))!;
      expect(n.upNext, 1);
    });

    test('rest at the end wraps round to the start', () {
      final n = nextInSplit([upper, null], [s(upper, 1)], dec(2))!;
      expect((n.current, n.upNext, n.rest), (1, 0, true));
    });
  });

  group('doneThisWeek', () {
    // 28 Dec 2026 is a Monday.
    final wednesday = dec(30);

    test('ticks the days trained since Monday, not before', () {
      final history = [s(upper, 27), s(lower, 28), s(legs, 29)];
      expect(doneThisWeek([upper, lower, legs], history, wednesday), {1, 2});
    });

    test('a repeated plan ticks the place the split had got to', () {
      const days = [push, upper, legs, push, upper, legs];
      final history = [s(push, 21), s(upper, 22), s(legs, 23), s(push, 28)];
      expect(doneThisWeek(days, history, wednesday), {3});
    });

    test('a split of seven days ticks from its start again', () {
      const week = [push, upper, legs, push, upper, legs, null];
      final history = [s(push, 21), s(upper, 22), s(push, 28)];
      expect(doneThisWeek(week, history, wednesday), {0});
    });

    test('a list of plans ticks the plans trained', () {
      final history = [s(legs, 27), s(push, 28), s(lower, 29), s(push, 30)];
      expect(doneThisWeek([upper, lower, push], history, wednesday), {1, 2});
    });

    test('nothing to tick', () {
      expect(doneThisWeek([upper, null], [], wednesday), isEmpty);
      expect(doneThisWeek([], [s(upper, 28)], wednesday), isEmpty);
      expect(doneThisWeek([null], [s(upper, 28)], wednesday), isEmpty);
    });
  });

  group('saved splits', () {
    late AppDatabase db;
    late int a;
    late int b;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db.seedCatalogueIfEmpty();
      final ex = (await db.catalogue()).first.id;
      a = await db.createPlan('Upper', [ex]);
      b = await db.createPlan('Lower', [ex]);
    });
    tearDown(() => db.close());

    test('keeps the order, repeats and rest days', () async {
      final id = await db.saveSplit(name: 'UL', days: [a, b, null, a]);
      expect(await db.daysOfSplit(id), [a, b, null, a]);
      await db.saveSplit(id: id, name: 'UL 2', days: [b, null]);
      expect(await db.daysOfSplit(id), [b, null]);
      expect((await db.allSplits()).single.name, 'UL 2');
    });

    test('the first split is active; only one is active', () async {
      final one = await db.saveSplit(name: 'One', days: [a]);
      final two = await db.saveSplit(name: 'Two', days: [b]);
      expect((await db.activeSplit())!.id, one);
      await db.setActiveSplit(two);
      expect((await db.activeSplit())!.id, two);
      expect((await db.allSplits()).where((s) => s.isActive).length, 1);
    });

    test('deleting a plan takes its days out of splits', () async {
      final id = await db.saveSplit(name: 'UL', days: [a, b, null, a]);
      await db.deletePlan(a);
      expect(await db.daysOfSplit(id), [b, null]);
    });

    test('a backup brings the splits back', () async {
      final id = await db.saveSplit(name: 'UL', days: [a, null, b]);
      final dir = Directory.systemTemp.createTempSync('split_test_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/b.sqlite';
      await db.exportTo(path);
      await db.deleteSplit(id);
      await db.restoreFrom(path);
      expect((await db.activeSplit())!.name, 'UL');
      expect(await db.daysOfSplit(id), [a, null, b]);
    });

    test('deleting a split keeps the plans', () async {
      final id = await db.saveSplit(name: 'UL', days: [a, b]);
      await db.deleteSplit(id);
      expect(await db.allSplits(), isEmpty);
      expect((await db.allDayPlans()).length, 2);
    });
  });
}
