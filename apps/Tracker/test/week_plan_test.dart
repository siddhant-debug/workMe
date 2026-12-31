import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/split.dart';
import 'package:tracker/logic/week_plan.dart';

void main() {
  // Monday 14 to Sunday 20 December 2026.
  DateTime day(int d) => DateTime(2026, 12, d);

  // Push, Pull, Legs, rest, Upper, Arms, rest.
  const week = <int?>[1, 2, 3, null, 4, 5, null];

  WeekPlan plan(
    List<int?> days,
    List<(int, int)> sessions,
    int today, {
    List<int> offSplit = const [],
  }) {
    final history = <PlanSession>[
      for (final (planId, d) in sessions) (planId: planId, date: day(d)),
    ];
    return weekPlan(
      days,
      history: history,
      trained: {
        for (final s in history) s.date,
        for (final d in offSplit) day(d),
      },
      today: DateTime(2026, 12, today, 18),
    );
  }

  /// A day as one word: "done", a plan id or "-" for rest, "*" for the card.
  String shape(WeekPlan p) => [
    for (final d in p.days)
      d.date == p.next?.date
          ? '*'
          : d.trained
          ? 'done'
          : '${d.planId ?? '-'}',
  ].join(' ');

  test('a rest day shows the days left of the week', () {
    final p = plan(week, [(1, 14), (2, 15), (3, 16)], 17);
    expect(shape(p), 'done done done - * 5 -');
    expect(p.next, (date: day(18), planId: 4));
  });

  test('a training day not yet done is the next one', () {
    final p = plan(week, [(1, 14)], 15);
    expect(shape(p), 'done * 3 - 4 5 -');
    expect(p.next, (date: day(15), planId: 2));
  });

  test('after training today, the next is tomorrow', () {
    final p = plan(week, [(1, 14), (2, 15)], 15);
    expect(shape(p), 'done done * - 4 5 -');
  });

  test('a missed workout moves along, and the past day reads rest', () {
    final p = plan(week, [(1, 14)], 17);
    expect(shape(p), 'done - - * 3 - 4');
    expect(p.next, (date: day(17), planId: 2));
  });

  test('a session outside the split leaves the split where it was', () {
    final p = plan(week, [(1, 14)], 15, offSplit: [15]);
    expect(shape(p), 'done done * 3 - 4 5');
  });

  test('a session outside the split on a rest day passes the rest', () {
    final p = plan(week, [(1, 14), (2, 15), (3, 16)], 17, offSplit: [17]);
    expect(shape(p), 'done done done done * 5 -');
  });

  test('with nothing left this week the next is Monday', () {
    final p = plan(week, [(4, 18), (5, 19)], 20);
    expect(p.next, (date: day(21), planId: 1));
    expect(shape(p), '- - - - done done -');
  });

  test('a split that is not a week carries on over the weekend', () {
    const three = <int?>[1, 2, null];
    final p = plan(three, [(1, 19), (2, 20)], 20);
    expect(p.next, (date: day(22), planId: 1));
  });

  test('a split with only rest days has nothing to come', () {
    final p = plan([null, null], [], 16);
    expect(p.next, isNull);
    expect(shape(p), '- - - - - - -');
  });

  test('box labels are short, and tell two of a kind apart', () {
    expect(
      dayLabels([
        'Push day',
        'Pull day',
        'Legs & Triceps',
        null,
        'Second pull day',
        'Second push day',
        'Pull day',
      ]),
      ['Push', 'Pull', 'Legs', null, 'Pull 2', 'Push 2', 'Pull'],
    );
    expect(dayLabels(['Day', 'Second']), ['Day', 'Second']);
  });

  test('when a plan was trained, in words', () {
    String at(DateTime? last) => trainedWhen(last, DateTime(2026, 12, 31, 9));
    expect(at(null), 'never trained');
    expect(at(DateTime(2026, 12, 31, 8)), 'today');
    expect(at(DateTime(2026, 12, 30, 23)), 'yesterday');
    expect(at(DateTime(2026, 12, 28)), 'Monday');
    expect(at(DateTime(2026, 12, 25)), 'Friday');
    expect(at(DateTime(2026, 12, 24)), '24 Dec');
    expect(at(DateTime(2025, 12, 24)), '24 Dec 2025');
  });
}
