import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/backup.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'plan_builder_screen.dart';
import 'session_screen.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import 'widgets/display.dart';
import 'widgets/empty_page.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/press_shrink.dart';
import 'widgets/primary_button.dart';
import 'widgets/sheen.dart';
import 'widgets/square_button.dart';
import 'workout_screen.dart';

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

TextStyle get _muted =>
    TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Tokens.muted);

class TodayView extends ConsumerStatefulWidget {
  const TodayView({super.key, required this.onStart});

  /// Called when there is no plan to start. It opens the Workout tab.
  final VoidCallback onStart;

  @override
  ConsumerState<TodayView> createState() => _TodayViewState();
}

class _TodayViewState extends ConsumerState<TodayView> {
  Future<void> _start(BuildContext context, WidgetRef ref, int? planId) async {
    if (planId == null) {
      widget.onStart();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => WorkoutScreen(planId: planId)),
    );
    ref
      ..invalidate(todayStatsProvider)
      ..invalidate(historyProvider);
  }

  Future<void> _continue(
    BuildContext context,
    WidgetRef ref,
    TodaySession c,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            WorkoutScreen(planId: c.planId, resumeWorkoutId: c.workoutId),
      ),
    );
    ref
      ..invalidate(todayStatsProvider)
      ..invalidate(historyProvider);
  }

  Future<void> _openSettings(BuildContext context, WidgetRef ref) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen()));
    // A message from Settings would otherwise cover the tab bar.
    if (context.mounted) ScaffoldMessenger.of(context).clearSnackBars();
    ref
      ..invalidate(todayStatsProvider)
      ..invalidate(plansProvider)
      ..invalidate(historyProvider);
  }

  Future<void> _addPlan(
    BuildContext context,
    WidgetRef ref,
    Widget screen,
  ) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
    if (!context.mounted) return;
    ref
      ..invalidate(plansProvider)
      ..invalidate(splitsProvider)
      ..invalidate(todayStatsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final stats = ref.watch(todayStatsProvider);
    final now = ref.watch(clockProvider)();
    return stats.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load: $e')),
      data: (s) => s.next == null
          ? _noPlan(context, ref, now)
          : s.trainedDays.isEmpty
          ? _firstDay(context, ref, s, s.next!, now)
          : _today(context, ref, s, s.next!, now),
    );
  }

  /// "Hi" with the name and the date, beside the settings button.
  Widget _greeting(BuildContext context, WidgetRef ref, DateTime now) {
    final name = ref.watch(prefsProvider).value?.name ?? '';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (name.isNotEmpty) Text('Hi $name', style: _hiStyle),
              Text(_date(now), style: _topStyle.copyWith(color: Tokens.muted)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _settingsButton(context, ref),
      ],
    );
  }

  /// There is a plan, and no workout yet.
  Widget _firstDay(
    BuildContext context,
    WidgetRef ref,
    TodayStats s,
    TodayPlan next,
    DateTime now,
  ) {
    final sets = ref.watch(prefsProvider).value?.sets ?? requiredSets;
    final more = next.rows.length - 3;
    Widget padded(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
      child: child,
    );
    return SafeArea(
      bottom: false,
      child: ListView(
        key: const Key('today-first'),
        padding: const EdgeInsets.only(top: 12, bottom: 120),
        children: [
          padded(_greeting(context, ref, now)),
          padded(_BackupNote(onTap: () => _openSettings(context, ref))),
          const SizedBox(height: 20),
          padded(
            Row(
              children: [
                _WeekBlocks(0, s.goal),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Fill your\nfirst block', style: _hiStyle),
                      Text('${s.goal} workouts a week', style: _muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          padded(_WeekDays(trained: s.trainedDays, now: now)),
          const SizedBox(height: 20),
          padded(
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Tokens.control,
                borderRadius: BorderRadius.circular(26),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Your first workout',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Tokens.accent,
                    ),
                  ),
                  Display(
                    next.plan.name,
                    44,
                    textKey: const Key('today-title'),
                  ),
                  const SizedBox(height: 8),
                  for (final r in next.rows.take(3))
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: Tokens.line)),
                      ),
                      child: Row(
                        children: [
                          Expanded(child: Text(r.name, style: _topStyle)),
                          const SizedBox(width: 12),
                          Text(
                            '$sets ${sets == 1 ? 'set' : 'sets'}',
                            style: _muted,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '${more > 0 ? 'and $more more. ' : ''}'
                    'What you lift today becomes the number to beat.',
                    style: _muted,
                  ),
                  const SizedBox(height: 12),
                  PrimaryButton(
                    'Start workout',
                    () => _start(context, ref, next.plan.id),
                    key: const Key('start-workout'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The week at the top and today's card at the bottom. It scrolls only when
  /// the two do not fit.
  Widget _today(
    BuildContext context,
    WidgetRef ref,
    TodayStats s,
    TodayPlan next,
    DateTime now,
  ) {
    final sessions = s.sessionsThisWeek;
    // Past the goal the blocks are full, so only the number is written.
    final count = sessions > s.goal ? '$sessions' : '$sessions of ${s.goal}';
    // Only a card about a workout needs the past ones.
    final past = s.session == null
        ? const <WorkoutDetail>[]
        : ref.watch(historyProvider).value ?? const <WorkoutDetail>[];
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.side, 12, Tokens.side, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _greeting(context, ref, now),
          _BackupNote(onTap: () => _openSettings(context, ref)),
          const SizedBox(height: 16),
          Semantics(
            container: true,
            label: '$count workouts this week',
            excludeSemantics: true,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Display(count, 62, textKey: const Key('week-headline')),
                      const Text('workouts this week', style: _topStyle),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _WeekBlocks(sessions, s.goal),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _WeekDays(trained: s.trainedDays, now: now),
          const SizedBox(height: 16),
          _WeekChain(s, now),
        ],
      ),
    );
    return SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                top,
                _card(
                  context,
                  ref,
                  s,
                  next,
                  past,
                  math.min(420, box.maxHeight / 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Today's one card: what to train, or what was trained.
  Widget _card(
    BuildContext context,
    WidgetRef ref,
    TodayStats s,
    TodayPlan next,
    List<WorkoutDetail> past,
    double minHeight,
  ) {
    final session = s.session;
    final restDays = session == null ? s.restDays : null;
    final (caption, note, name) = session != null
        ? (
            session.finished ? 'Done today' : 'Not finished yet',
            '',
            session.planName,
          )
        : restDays != null
        ? ('Today', '', 'Rest day')
        : ('Today', _exercises(next.rows.length), next.plan.name);
    var change = note;
    int? minutes;
    if (session != null) {
      final detail = past
          .where((w) => w.workout.id == session.workoutId)
          .firstOrNull;
      if (detail != null) {
        minutes = minutesOf(detail);
        if (session.finished) {
          change = onLastTime(changeOnLast(detail, past).percent);
        }
      }
    }
    final rule = BorderSide(color: Tokens.onHero, width: 2);

    final Widget middle;
    final Widget buttons;
    PrimaryButton button(
      String label,
      VoidCallback onPressed,
      String key, {
      IconData? icon,
    }) => PrimaryButton(
      label,
      onPressed,
      key: Key(key),
      icon: icon,
      glossy: true,
      height: 62,
      background: Tokens.heroAccent,
      foreground: Tokens.hero,
    );

    if (session != null) {
      middle = Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(top: rule, bottom: rule),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 12,
          children: [
            _Figure('${fmtThousands(session.volume)} kg', 'moved'),
            _Figure('${session.sets}', session.sets == 1 ? 'set' : 'sets'),
            if (minutes != null) _Figure('$minutes min', 'time'),
          ],
        ),
      );
      buttons = session.finished
          ? Row(
              children: [
                Expanded(
                  child: button(
                    'See workout',
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            SessionScreen(sessionId: session.workoutId),
                      ),
                    ),
                    'see-workout',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: PressShrink(
                    builder: (states) => OutlinedButton(
                      key: const Key('reopen-workout'),
                      statesController: states,
                      onPressed: () => _continue(context, ref, session),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Tokens.onHero,
                        side: rule,
                        minimumSize: const Size.fromHeight(62),
                        shape: const StadiumBorder(),
                        textStyle: const TextStyle(
                          fontFamily: Tokens.font,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Reopen', textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ],
            )
          : button(
              'Continue workout',
              () => _continue(context, ref, session),
              'continue-workout',
            );
    } else if (restDays != null) {
      final when = restDays == 1
          ? 'Tomorrow is ${next.plan.name}'
          : '${next.plan.name} is in $restDays days';
      middle = Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(border: Border(top: rule)),
        child: Text(
          '$when, with ${_exercises(next.rows.length)}.',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            height: 1.35,
          ),
        ),
      );
      buttons = button(
        'Train it today',
        () => _start(context, ref, next.plan.id),
        'start-workout',
      );
    } else {
      // At the largest text sizes the target has no room beside the name.
      final stacked = MediaQuery.textScalerOf(context).scale(1) > 2;
      Widget exercise(TodayRow r) {
        final name = Text(
          r.name,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        );
        final target = Text(
          _target(r),
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        );
        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [name, target],
              )
            : Row(
                children: [
                  Expanded(child: name),
                  const SizedBox(width: 12),
                  target,
                ],
              );
      }

      middle = Column(
        children: [
          for (final r in next.rows.take(3))
            Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(border: Border(top: rule)),
              child: exercise(r),
            ),
        ],
      );
      buttons = button(
        'Start',
        () => _start(context, ref, next.plan.id),
        'start-workout',
        icon: Icons.play_arrow,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Sheen(
        key: const Key('today-card'),
        color: Tokens.hero,
        radius: Tokens.panelRadius,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            // The floating tab bar lies over the bottom of the card.
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 100),
            child: OnHero(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      HeroCaption(caption, change),
                      const SizedBox(height: 8),
                      Display(
                        name,
                        50,
                        color: Tokens.heroAccent,
                        textKey: const Key('today-title'),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: middle,
                  ),
                  buttons,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// There is no plan yet.
  Widget _noPlan(BuildContext context, WidgetRef ref, DateTime now) {
    return EmptyPage(
      key: const Key('today-no-plan'),
      top: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _greeting(context, ref, now),
          _BackupNote(onTap: () => _openSettings(context, ref)),
        ],
      ),
      art: const Column(
        children: [
          Padding(
            padding: EdgeInsets.only(left: 28),
            child: Dashed(width: 96, height: 30, radius: 9),
          ),
          SizedBox(height: 6),
          Padding(
            padding: EdgeInsets.only(right: 24),
            child: Dashed(width: 120, height: 30, radius: 9),
          ),
          SizedBox(height: 6),
          Padding(
            padding: EdgeInsets.only(left: 18),
            child: Dashed(width: 120, height: 30, radius: 9),
          ),
        ],
      ),
      title: 'No plan yet',
      text:
          'A plan is the list of exercises for a day. Pick one and your '
          'first workout is ready.',
      actions: [
        PrimaryButton(
          'Pick a ready plan',
          () => _addPlan(context, ref, const SetupScreen(startAtPlan: true)),
          key: const Key('empty-ready'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('empty-own'),
          onPressed: () => _addPlan(context, ref, const PlanBuilderScreen()),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
          child: const Text('Build my own'),
        ),
      ],
    );
  }

  Widget _settingsButton(BuildContext context, WidgetRef ref) => SquareButton(
    Icons.settings_outlined,
    'Settings',
    () => _openSettings(context, ref),
    key: const Key('settings-button'),
  );
}

const _topStyle = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
const _hiStyle = TextStyle(
  fontSize: 26,
  fontWeight: FontWeight.w800,
  height: 1.15,
);

/// "Tuesday, 29 December".
String _date(DateTime d) =>
    '${weekdayName(d)}, ${d.day} ${_months[d.month - 1]}';

String _exercises(int n) => '$n ${n == 1 ? 'exercise' : 'exercises'}';

/// What to do in [row] today, "New" with nothing to go on.
String _target(TodayRow row) {
  final t = row.target;
  return t == null
      ? 'New'
      : fmtSet(SetLog(t.weightKg, t.reps), bodyweight: row.bodyweight);
}

/// Asks for a backup when none was made, or the last one is old and there are
/// new sessions since. Shows nothing otherwise, or when the reminder is off.
class _BackupNote extends ConsumerWidget {
  const _BackupNote({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(prefsProvider).value?.backupReminder ?? false;
    final status = ref.watch(backupStatusProvider).value;
    if (!on || status == null) return const SizedBox.shrink();
    if (status.level != BackupLevel.never && status.level != BackupLevel.due) {
      return const SizedBox.shrink();
    }
    final now = ref.watch(clockProvider)();
    final text = status.level == BackupLevel.never
        ? 'Not backed up yet. Your sessions are only on this phone.'
        : 'Last backup ${agoText(status.lastAt!, now)}. '
              '${status.sessionsSince} new '
              '${status.sessionsSince == 1 ? 'session is' : 'sessions are'} '
              'not saved.';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: InkWell(
        key: const Key('backup-note'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Tokens.coral, width: 1.5),
          ),
          child: Row(
            children: [
              const Icon(Icons.cloud_off_outlined, size: 18),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// The weekly goal as a stack of numbered blocks, 1 at the bottom, filled for
/// each workout done.
class _WeekBlocks extends StatelessWidget {
  const _WeekBlocks(this.done, this.goal);

  final int done;
  final int goal;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    // Each block sits forward or back of the one under it, like Jenga.
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var n = goal; n >= 1; n--)
        Padding(
          padding: EdgeInsets.only(
            top: n == goal ? 0 : 4,
            left: n.isEven ? 16 : 0,
            right: n.isEven ? 0 : 16,
          ),
          child: Sheen(
            color: n <= done ? Tokens.accent : Tokens.control,
            radius: 6,
            child: SizedBox(
              key: Key('week-block-$n'),
              width: 58,
              // Above 5 they are shorter, so the stack stays about as tall.
              height: goal > 5 ? 13 : 18,
              // The block has a fixed size, so large text shrinks to fit.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$n',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: n <= done ? Tokens.bg : Tokens.muted,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// A number with what it counts under it. [color] is the label's, null for the
/// colour of the text around it.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label, {this.color});

  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    ),
  );
}

const _dayStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);

/// This week's seven days: a tick on each one trained, a ring on today.
class _WeekDays extends StatelessWidget {
  const _WeekDays({required this.trained, required this.now});

  final Set<DateTime> trained;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final monday = weekStart(now);
    final today = DateTime(now.year, now.month, now.day);
    Widget day(int i) {
      final date = DateTime(monday.year, monday.month, monday.day + i);
      final done = trained.contains(date);
      return Column(
        children: [
          Text(
            _letters[i],
            style: _dayStyle.copyWith(
              color: date == today ? Tokens.text : Tokens.muted,
            ),
          ),
          const SizedBox(height: 4),
          // The ring is kept clear of the circle on every day, so they line up.
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: date == today ? Tokens.text : Colors.transparent,
                width: 2,
              ),
            ),
            child: Sheen(
              color: done ? Tokens.accent : Tokens.control,
              radius: 16,
              child: SizedBox.square(
                dimension: 32,
                child: done
                    ? Icon(
                        Icons.check,
                        key: Key('day-done-${date.month}-${date.day}'),
                        size: 19,
                        color: Tokens.bg,
                      )
                    : null,
              ),
            ),
          ),
        ],
      );
    }

    return Row(
      key: const Key('week-row'),
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      // On a narrow screen the days shrink to fit.
      children: [
        for (var i = 0; i < 7; i++)
          Flexible(
            child: FittedBox(fit: BoxFit.scaleDown, child: day(i)),
          ),
      ],
    );
  }
}

/// The last weeks as a chain, a link filled for each week the goal was
/// reached, under the streak in words. Tapping it opens the weeks.
class _WeekChain extends StatelessWidget {
  const _WeekChain(this.stats, this.now);

  final TodayStats stats;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 18, fontWeight: FontWeight.w700);
    final streak = stats.streak;
    final days = stats.streakDays;
    final weeks = stats.recentWeeks;
    final monday = weekStart(now);
    final box = Sheen(
      color: Tokens.control,
      radius: 22,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      Text(
                        streak == 0
                            ? '${stats.goal} workouts this week starts a streak'
                            : '$streak ${streak == 1 ? 'week' : 'weeks'} in a '
                                  'row',
                        style: streak == 0
                            ? style.copyWith(fontSize: 15)
                            : style,
                      ),
                      if (streak > 0)
                        Text(
                          '$days ${days == 1 ? 'day' : 'days'} trained',
                          style: _muted,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, size: 20, color: Tokens.muted),
              ],
            ),
            const SizedBox(height: 11),
            Row(
              spacing: 6,
              children: [
                for (final (i, n) in weeks.indexed)
                  Expanded(
                    child: _link(
                      i,
                      n >= stats.goal,
                      i == weeks.length - 1
                          ? null
                          : DateTime(
                              monday.year,
                              monday.month,
                              monday.day - 7 * (weeks.length - 1 - i),
                            ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    return PressShrink(
      builder: (states) => InkWell(
        key: const Key('week-chain'),
        statesController: states,
        borderRadius: BorderRadius.circular(22),
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => _WeeksDialog(stats, now),
        ),
        child: Semantics(button: true, hint: 'Opens your weeks', child: box),
      ),
    );
  }

  /// The [i]th link. [week] is its Monday, null for this week.
  Widget _link(int i, bool reached, DateTime? week) {
    final date = week == null ? null : '${week.day} ${months[week.month - 1]}';
    final open = week == null && !reached;
    return Semantics(
      key: Key('week-link-$i'),
      container: true,
      label:
          '${date == null ? 'This week' : 'Week of $date'}, '
          'goal ${reached
              ? 'reached'
              : open
              ? 'not reached yet'
              : 'not reached'}',
      child: open
          ? Dashed(height: 12, radius: 6, color: Tokens.accent)
          : Container(
              height: 12,
              decoration: BoxDecoration(
                color: reached
                    ? Tokens.accent
                    : Tokens.muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
    );
  }
}

/// The last five weeks against the goal, and the totals of all time.
class _WeeksDialog extends StatelessWidget {
  const _WeeksDialog(this.stats, this.now);

  final TodayStats stats;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final streak = stats.streak;
    final goal = stats.goal;
    final left = goal - stats.sessionsThisWeek;
    final weeks = stats.recentWeeks.reversed.toList();
    final monday = weekStart(now);
    final days = stats.trainedDays.length;

    Widget week(int back, int n) {
      final date = DateTime(monday.year, monday.month, monday.day - 7 * back);
      final color = n >= goal && back > 0
          ? Tokens.accent
          : n == 0 && back > 0
          ? Tokens.muted
          : Tokens.text;
      final style = TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        color: color,
      );
      Widget fixed(double width, Alignment alignment, String text) => SizedBox(
        width: width,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: Text(text, style: style),
        ),
      );
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: Tokens.line)),
        ),
        child: Row(
          children: [
            fixed(
              56,
              Alignment.centerLeft,
              back == 0 ? 'Now' : '${date.day} ${months[date.month - 1]}',
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ExcludeSemantics(
                child: Row(
                  spacing: 4,
                  children: [
                    for (var i = 0; i < goal; i++)
                      Expanded(
                        child: Container(
                          height: 12,
                          decoration: BoxDecoration(
                            color: i < n
                                ? Tokens.accent
                                : Tokens.muted.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            fixed(48, Alignment.centerRight, '$n of $goal'),
          ],
        ),
      );
    }

    return Dialog(
      key: const Key('weeks-dialog'),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(16),
      child: Sheen(
        color: Tokens.control,
        radius: Tokens.panelRadius,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: streak == 0
                            ? const [TextSpan(text: 'No streak yet')]
                            : [
                                TextSpan(
                                  text: '$streak',
                                  style: TextStyle(
                                    fontSize: 56,
                                    color: Tokens.accent,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      ' ${streak == 1 ? 'week' : 'weeks'} '
                                      'in a row',
                                ),
                              ],
                      ),
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SquareButton(
                    Icons.close,
                    'Close',
                    () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                left <= 0
                    ? 'This week is done.'
                    : '$left more ${left == 1 ? 'workout' : 'workouts'} this '
                          'week ${left == 1 ? 'makes' : 'make'} it '
                          '${streak + 1}.',
                style: const TextStyle(fontSize: 16, height: 1.4),
              ),
              const SizedBox(height: 6),
              for (final (back, n) in weeks.indexed) week(back, n),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 16,
                runSpacing: 10,
                children: [
                  _Figure(
                    '$days',
                    days == 1 ? 'day trained' : 'days trained',
                    color: Tokens.muted,
                  ),
                  _Figure(
                    '${fmtThousands(stats.totalKg)} kg',
                    'moved in total',
                    color: Tokens.muted,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
