import 'package:flutter/material.dart';

import '../db/database.dart';
import '../logic/format.dart';
import '../logic/split.dart';
import '../logic/week_plan.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'session_screen.dart';
import 'widgets/display.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/sheen.dart';

const _short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

TextStyle get _small =>
    TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Tokens.muted);

/// The followed split's week: a row a day, and a card for the next workout in
/// its place among them.
class WorkoutWeek extends StatelessWidget {
  const WorkoutWeek({
    super.key,
    required this.split,
    required this.plans,
    required this.history,
    required this.now,
    required this.done,
    required this.goal,
    required this.onStart,
    required this.onOpen,
  });

  final SplitSummary split;
  final List<PlanSummary> plans;

  /// Newest first.
  final List<WorkoutDetail> history;
  final DateTime now;

  /// Sessions this week, and the weekly goal. Null while they load.
  final int? done;
  final int? goal;

  final void Function(int planId) onStart;

  /// Shows the session of a done row.
  final void Function(int sessionId) onOpen;

  @override
  Widget build(BuildContext context) {
    final byDay = <DateTime, List<WorkoutDetail>>{};
    final sessions = <PlanSession>[];
    for (final w in history.reversed) {
      final at = w.workout.startedAt;
      (byDay[DateTime(at.year, at.month, at.day)] ??= []).add(w);
      final planId = w.workout.planId;
      if (planId != null) sessions.add((planId: planId, date: at));
    }
    final week = weekPlan(
      split.days,
      history: sessions,
      trained: byDay.keys.toSet(),
      today: now,
    );
    final byId = {for (final p in plans) p.plan.id: p};
    final next = week.next;
    final nextPlan = next == null ? null : byId[next.planId];
    final count = done == null || goal == null
        ? ''
        : done! > goal!
        ? '$done done'
        : '$done of $goal done';

    // The card stands where the next day is, or after the week.
    final before = <Widget>[];
    final after = <Widget>[];
    var rows = before;
    for (final d in week.days) {
      if (nextPlan != null && d.date == next!.date) {
        rows = after;
        continue;
      }
      // A row a session, so that each can be opened.
      final trained = byDay[d.date];
      if (trained == null) {
        rows.add(_row(d, null, byId[d.planId]));
      } else {
        for (final (i, session) in trained.indexed) {
          rows.add(_row(d, session, null, nth: i));
        }
      }
    }

    final title = Text(
      split.split.name,
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
    );
    final counted = Text(count, key: const Key('week-done'), style: _small);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
          // At the largest text sizes the count has no room beside the name.
          child: MediaQuery.textScalerOf(context).scale(1) > 2
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, counted],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 12),
                    counted,
                  ],
                ),
        ),
        _list(before),
        if (nextPlan != null) _card(next!.date, nextPlan),
        _list(after),
      ],
    );
  }

  Widget _list(List<Widget> rows) => Padding(
    padding: const EdgeInsets.fromLTRB(Tokens.side, 4, Tokens.side, 10),
    child: Column(
      children: [
        for (final (i, row) in rows.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              border: i == rows.length - 1
                  ? null
                  : Border(bottom: BorderSide(color: Tokens.line)),
            ),
            child: row,
          ),
      ],
    ),
  );

  /// [nth] is 0 for the day's first row, which alone names the day.
  Widget _row(
    WeekPlanDay day,
    WorkoutDetail? session,
    PlanSummary? plan, {
    int nth = 0,
  }) {
    final Widget mark;
    final String name;
    var trailing = '';
    var trailingColor = Tokens.muted;
    var faded = false;
    if (session != null) {
      mark = Sheen(
        color: Tokens.hero,
        radius: 12,
        child: SizedBox.square(
          dimension: 24,
          child: Icon(
            Icons.check,
            size: 16,
            color: Tokens.onHero,
            semanticLabel: 'Done',
          ),
        ),
      );
      name = session.planName ?? 'Workout';
      // Half a workout would read as a big drop.
      final percent = session.workout.endedAt == null
          ? null
          : changeOnLast(session, history).percent;
      if (percent != null) {
        trailing = '${fmtSigned(percent)}%';
        trailingColor = percent < 0 ? Tokens.down : Tokens.accent;
      }
    } else if (plan != null) {
      mark = Semantics(
        label: 'To come',
        child: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Tokens.muted, width: 2),
          ),
        ),
      );
      name = plan.plan.name;
      trailing = plan.count == 1 ? '1 exercise' : '${plan.count} exercises';
    } else {
      mark = Icon(Icons.bedtime_outlined, size: 20, color: Tokens.muted);
      name = 'Rest';
      faded = true;
    }
    final row = MergeSemantics(
      child: ConstrainedBox(
        key: Key(
          'week-day-${day.date.weekday}${nth == 0 ? '' : '-${nth + 1}'}',
        ),
        constraints: const BoxConstraints(minHeight: 47),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 38),
                child: nth == 0
                    ? Text(_short[day.date.weekday - 1], style: _small)
                    : null,
              ),
              const SizedBox(width: 10),
              SizedBox(width: 24, child: Center(child: mark)),
              const SizedBox(width: 10),
              // The figure drops under the name when both do not fit.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: faded ? Tokens.muted : Tokens.text,
                      ),
                    ),
                    if (trailing.isNotEmpty)
                      Text(
                        trailing,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: trailingColor,
                        ),
                      ),
                  ],
                ),
              ),
              if (session != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, size: 20, color: Tokens.muted),
              ],
            ],
          ),
        ),
      ),
    );
    if (session == null) return row;
    return InkWell(onTap: () => onOpen(session.workout.id), child: row);
  }

  Widget _card(DateTime date, PlanSummary plan) {
    final today = DateTime(now.year, now.month, now.day);
    // A weekday name alone would be the wrong week seven days out.
    final when = date == today
        ? 'today'
        : date.isBefore(DateTime(today.year, today.month, today.day + 7))
        ? weekdayName(date)
        : fmtDayDate(date);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Sheen(
        key: const Key('next-card'),
        color: Tokens.hero,
        radius: Tokens.panelRadius,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: OnHero(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      'Next, $when',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      plan.count == 1
                          ? '1 exercise'
                          : '${plan.count} exercises',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Display(plan.plan.name, 40, color: Tokens.onHero),
                const SizedBox(height: 16),
                PrimaryButton(
                  'Start it now',
                  () => onStart(plan.plan.id),
                  key: const Key('start-next'),
                  icon: Icons.play_arrow,
                  glossy: true,
                  background: Tokens.heroAccent,
                  foreground: Tokens.hero,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
