import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logic/backup.dart';
import '../logic/format.dart';
import '../logic/split.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/target_kind.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'plan_builder_screen.dart';
import 'settings_screen.dart';
import 'widgets/day_picker.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheet_row.dart';
import 'widgets/square_button.dart';
import 'workout_screen.dart';

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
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

TextStyle get _muted => TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w500,
  color: Tokens.muted,
);

class TodayView extends ConsumerStatefulWidget {
  const TodayView({super.key, required this.onStart});

  /// Called when there is no plan to start. It opens the Workout tab.
  final VoidCallback onStart;

  @override
  ConsumerState<TodayView> createState() => _TodayViewState();
}

class _TodayViewState extends ConsumerState<TodayView> {
  /// The day picked instead of the suggested one, and when it was picked: a
  /// pick does not last into tomorrow.
  ({int index, DateTime day})? _pick;

  Future<void> _start(BuildContext context, WidgetRef ref, int? planId) async {
    if (planId == null) {
      widget.onStart();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => WorkoutScreen(planId: planId)),
    );
    ref.invalidate(todayStatsProvider);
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

  Future<void> _buildFirstPlan(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PlanBuilderScreen()),
    );
    ref
      ..invalidate(plansProvider)
      ..invalidate(splitsProvider)
      ..invalidate(todayStatsProvider);
  }

  @override
  Widget build(BuildContext context) {
    // A workout started or removed since the pick ends the pick.
    ref.listen(todayStatsProvider, (before, after) {
      if (_pick != null &&
          before?.value?.session?.workoutId !=
              after.value?.session?.workoutId) {
        setState(() => _pick = null);
      }
    });
    final stats = ref.watch(todayStatsProvider);
    final now = ref.watch(clockProvider)();
    return stats.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load: $e')),
      data: (s) => s.next == null
          ? _firstOpen(context, ref)
          : _today(context, ref, s, s.next!, now),
    );
  }

  Widget _today(
    BuildContext context,
    WidgetRef ref,
    TodayStats s,
    TodayPlan next,
    DateTime now,
  ) {
    final split = s.split;
    final session = s.session;
    final days = s.days;
    final ids = [for (final d in days) d?.planId];

    // Which day was trained today, and what Today would show by itself: that
    // day, else what the split or the oldest plan says.
    final back = split == null ? 0 : daysSincePlan(ids, split.upNext);
    int? trained;
    if (session != null) {
      final i = split == null
          ? ids.indexOf(session.planId)
          : (split.upNext - back) % ids.length;
      if (i >= 0 && ids[i] == session.planId) trained = i;
    }
    final suggested = session != null
        ? trained
        : split?.current ?? ids.indexOf(next.plan.id);

    final pick = _pick;
    final picked =
        pick != null &&
            pick.day == DateTime(now.year, now.month, now.day) &&
            pick.index != suggested &&
            pick.index < days.length
        ? days[pick.index]
        : null;
    final plan = picked == null || picked.planId == next.plan.id
        ? next
        : ref.watch(pickedPlanProvider(picked.planId)).value;
    // Empty for the moment it takes to read a picked plan.
    final rows = plan?.rows ?? const <TodayRow>[];

    final shownSession = picked == null ? session : null;
    final rest =
        picked == null && session == null && (split?.rest ?? false);
    final when = split == null || (session != null && trained == null)
        ? null
        : switch (session != null ? back : _daysAhead(ids, split.current)) {
            1 => 'Tomorrow',
            final n => 'In $n days',
          };
    final sessions = s.sessionsThisWeek;
    final count = sessions < weeklySessionGoal
        ? '$sessions of $weeklySessionGoal'
        : sessions == weeklySessionGoal
        ? '$weeklySessionGoal for $weeklySessionGoal'
        : '$sessions this week';
    final date =
        '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}';

    return PanelPage(
      top: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(date, style: _topStyle)),
              const SizedBox(width: 12),
              _settingsButton(context, ref),
            ],
          ),
          const SizedBox(height: 8),
          rest
              ? const Display(
                  'Nothing to beat today',
                  36,
                  textKey: Key('week-headline'),
                )
              : Display(count, 64, textKey: const Key('week-headline')),
          const SizedBox(height: 4),
          Text(
            s.shareAtLeast8 == null
                ? 'No sets logged this week'
                : '${fmtThousands(s.volume)} kg moved, '
                      '${(s.shareAtLeast8! * 100).round()}% of sets at 8+ reps',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          _Month(now: now, trained: s.daysTrained, rest: rest),
          _BackupNote(onTap: () => _openSettings(context, ref)),
        ],
      ),
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroCaption(
            shownSession != null
                ? (shownSession.finished ? 'Done today' : 'Not finished yet')
                : picked != null
                ? 'Your pick'
                : rest
                ? 'Rest day'
                : 'Today\'s workout',
            shownSession != null
                ? '${shownSession.sets} '
                      '${shownSession.sets == 1 ? 'set' : 'sets'}'
                // A rest day has no exercises, so it shows the week's sessions.
                : rest
                ? (sessions > weeklySessionGoal ? count : '$count this week')
                : plan == null
                ? ''
                : _exercises(rows.length),
          ),
          const SizedBox(height: 4),
          Display(
            shownSession?.planName ??
                picked?.name ??
                (rest ? 'Rest' : next.plan.name),
            rest ? 148 : 88,
            color: Tokens.heroAccent,
            textKey: const Key('today-title'),
          ),
          if (days.length > 1) ...[
            const SizedBox(height: 4),
            Text(
              split == null
                  ? 'Tap a plan to train it instead'
                  : '${split.name}. Tap a day to train it instead',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Tokens.heroAccent,
              ),
            ),
            const SizedBox(height: 8),
            DayPicker(
              [for (final d in days) d?.name],
              onHero: true,
              selected: picked != null ? pick!.index : suggested,
              done: session != null && session.finished ? trained : null,
              onSelect: (i) => setState(
                () => _pick = (
                  index: i,
                  day: DateTime(now.year, now.month, now.day),
                ),
              ),
            ),
          ],
          if (shownSession != null) ...[
            const SizedBox(height: 16),
            if (shownSession.finished) ...[
              Text(
                '${fmtAmount(shownSession.volume)} kg moved',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Tokens.heroAccent,
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('reopen-workout'),
                  onPressed: () => _continue(context, ref, shownSession),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                    foregroundColor: Tokens.onHero,
                  ),
                  child: const Text('Finished by mistake? Reopen it'),
                ),
              ),
            ] else
              PrimaryButton(
                'Continue workout',
                () => _continue(context, ref, shownSession),
                key: const Key('continue-workout'),
              ),
          ] else if (!rest) ...[
            const SizedBox(height: 16),
            _Counts(rows: rows),
            PrimaryButton(
              'Start workout',
              () => _start(context, ref, picked?.planId ?? next.plan.id),
              key: const Key('start-workout'),
            ),
          ],
        ],
      ),
      sheet: [
        if (shownSession != null) ...[
          SectionHead(
            'Next: ${next.plan.name}',
            trailing: when == null ? null : Text(when, style: _muted),
          ),
          Text('What to beat', style: _muted),
          for (final (i, r) in next.rows.indexed)
            _TargetRow(row: r, first: i == 0),
        ] else if (rest) ...[
          SheetRow(
            'Next: ${next.plan.name}',
            _exercises(next.rows.length),
            valueCaption: when,
            first: true,
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('start-workout'),
            onPressed: () => _start(context, ref, next.plan.id),
            style: _quiet,
            child: Text(
              'Start ${next.plan.name} anyway',
              textAlign: TextAlign.center,
            ),
          ),
        ] else ...[
          SectionHead(
            'Beat last time',
            trailing: Text('kg × reps', style: _muted),
          ),
          for (final (i, r) in rows.indexed)
            _TargetRow(row: r, first: i == 0),
        ],
      ],
    );
  }

  /// There is no plan yet.
  Widget _firstOpen(BuildContext context, WidgetRef ref) {
    return PanelPage(
      top: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Welcome to PlusOne', style: _topStyle),
              ),
              const SizedBox(width: 12),
              _settingsButton(context, ref),
            ],
          ),
          const SizedBox(height: 8),
          const Display('Beat last time.', 48),
          _BackupNote(onTap: () => _openSettings(context, ref)),
        ],
      ),
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Display('No plans yet', 60, color: Tokens.heroAccent),
          const SizedBox(height: 8),
          Text(
            'Pick exercises from the catalogue.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Tokens.heroAccent,
            ),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            'Build your first plan',
            () => _buildFirstPlan(context, ref),
            key: const Key('start-workout'),
          ),
        ],
      ),
      sheet: [
        const SectionHead('How it works'),
        const _Step(
          1,
          'Log your sets',
          'Weight and reps, one tap each',
          first: true,
        ),
        const _Step(
          2,
          'Get a target',
          'Worked out from what you did last time',
        ),
        const _Step(3, 'Beat it', 'One more rep, or a little more weight'),
        const SizedBox(height: 16),
        Text(
          'No account, no ads. Your workouts stay on this phone.',
          style: _muted,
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

/// A button that is not the lime one.
ButtonStyle get _quiet => FilledButton.styleFrom(
  backgroundColor: Tokens.control,
  foregroundColor: Tokens.text,
  minimumSize: const Size(44, 44),
  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
);

String _exercises(int n) => '$n ${n == 1 ? 'exercise' : 'exercises'}';

/// How many days from [current] to the next day of the split with a plan.
int _daysAhead(List<int?> days, int current) {
  final n = days.length;
  for (var k = 1; k < n; k++) {
    if (days[(current + k) % n] != null) return k;
  }
  return n;
}

/// "3 to beat, 4 to match, 1 brand new". A zero count is left out.
class _Counts extends StatelessWidget {
  const _Counts({required this.rows});

  final List<TodayRow> rows;

  @override
  Widget build(BuildContext context) {
    final kinds = [for (final r in rows) targetKind(r.last, r.target)];
    final counts = [
      for (final (kind, label) in const [
        (TargetKind.beat, 'to\nbeat'),
        (TargetKind.match, 'to\nmatch'),
        (TargetKind.fresh, 'brand\nnew'),
      ])
        if (kinds.contains(kind)) (kinds.where((k) => k == kind).length, label),
    ];
    if (counts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Wrap(
        spacing: 22,
        runSpacing: 8,
        children: [
          for (final (n, label) in counts)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$n',
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    color: Tokens.heroAccent,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    color: Tokens.heroAccent,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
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
              Expanded(
                child: Text(text, style: const TextStyle(fontSize: 14)),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// This month, Monday first, with a tick on each day trained.
class _Month extends StatelessWidget {
  const _Month({required this.now, required this.trained, required this.rest});

  final DateTime now;

  /// Days of this month with a session.
  final Set<int> trained;

  /// Today is a rest day of the split.
  final bool rest;

  @override
  Widget build(BuildContext context) {
    // Empty places before the 1st.
    final lead = DateTime(now.year, now.month).weekday - 1;
    final count = DateTime(now.year, now.month + 1, 0).day;
    final weeks = (lead + count + 6) ~/ 7;
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text(
                  _letters[i],
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: now.weekday == i + 1 ? Tokens.text : Tokens.muted,
                  ),
                ),
              ),
          ],
        ),
        for (var week = 0; week < weeks; week++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(child: Center(child: _cell(week * 7 + i - lead + 1))),
              ],
            ),
          ),
      ],
    );
  }

  Widget _cell(int day) {
    final count = DateTime(now.year, now.month + 1, 0).day;
    if (day < 1 || day > count) return const SizedBox(height: 32);
    return _Day(
      key: Key('day-$day'),
      day: day,
      trained: trained.contains(day),
      isToday: day == now.day,
      rest: day == now.day && rest,
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({
    super.key,
    required this.day,
    required this.trained,
    required this.isToday,
    required this.rest,
  });

  final int day;
  final bool trained;
  final bool isToday;

  /// Today is a rest day of the split.
  final bool rest;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$day${trained ? ', trained' : ''}${isToday ? ', today' : ''}',
      excludeSemantics: true,
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Tokens.control,
          border: isToday ? Border.all(color: Tokens.text, width: 2) : null,
        ),
        child: trained
            ? Icon(Icons.check, size: 19, color: Tokens.accent)
            : rest
            ? Icon(
                Icons.bedtime_outlined,
                key: const Key('rest-marker'),
                size: 17,
                color: Tokens.muted,
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$day',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                    color: isToday ? Tokens.text : Tokens.muted,
                  ),
                ),
              ),
      ),
    );
  }
}

/// One exercise of the plan: what was done last time and what to do now.
class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.row, required this.first});

  final TodayRow row;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final t = row.target;
    final last = [
      for (final s in row.last) fmtSet(s, bodyweight: row.bodyweight),
    ];
    return SheetRow(
      row.name,
      row.last.isEmpty ? 'No previous session' : 'Last ${last.join(', ')}',
      value: t == null
          ? 'New'
          : fmtSet(SetLog(t.weightKg, t.reps), bodyweight: row.bodyweight),
      valueCaption: targetHint(row.last, t),
      first: first,
    );
  }
}

/// One numbered line of "How it works".
class _Step extends StatelessWidget {
  const _Step(this.number, this.title, this.caption, {this.first = false});

  final int number;
  final String title;
  final String caption;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                color: Tokens.accent,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(caption, style: _muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
