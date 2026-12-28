import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logic/backup.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../logic/target_kind.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'plan_builder_screen.dart';
import 'settings_screen.dart';
import 'widgets/display.dart';
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheet_row.dart';
import 'widgets/split_line.dart';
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

const _muted = TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w500,
  color: Tokens.muted,
);

class TodayView extends ConsumerWidget {
  const TodayView({super.key, required this.onStart});

  /// Called when there is no plan to start. It opens the Workout tab.
  final VoidCallback onStart;

  Future<void> _start(BuildContext context, WidgetRef ref, int? planId) async {
    if (planId == null) {
      onStart();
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
    ContinueInfo c,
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
  Widget build(BuildContext context, WidgetRef ref) {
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
    final rest = split?.rest ?? false;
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
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(date, style: _topStyle),
                    Text('${s.streak} week streak', style: _topStyle),
                  ],
                ),
              ),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++)
                _Day(
                  letter: _letters[i],
                  trained: s.daysTrained.contains(i + 1),
                  isToday: now.weekday == i + 1,
                  rest: now.weekday == i + 1 && rest && !split!.trainedToday,
                ),
            ],
          ),
          _BackupNote(onTap: () => _openSettings(context, ref)),
        ],
      ),
      hero: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroCaption(
            split == null
                ? ''
                : 'Day ${split.current + 1} of ${split.days.length}',
            // A rest day has no exercises, so it shows the week's sessions.
            rest
                ? (sessions > weeklySessionGoal ? count : '$count this week')
                : '${next.rows.length} '
                      '${next.rows.length == 1 ? 'exercise' : 'exercises'}',
          ),
          const SizedBox(height: 4),
          Display(
            !rest
                ? next.plan.name
                : split!.trainedToday
                ? 'Rest comes next'
                : 'Rest',
            rest ? 148 : 88,
            color: Tokens.accent,
            textKey: const Key('today-title'),
          ),
          if (split != null) ...[
            const SizedBox(height: 4),
            Text(
              split.name,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Tokens.accent,
              ),
            ),
            const SizedBox(height: 8),
            SplitLine(split.days, split.current),
          ],
          if (!rest) ...[
            const SizedBox(height: 16),
            _Counts(rows: next.rows),
            PrimaryButton(
              'Start workout',
              () => _start(context, ref, next.plan.id),
              key: const Key('start-workout'),
            ),
          ],
        ],
      ),
      sheet: [
        _ContinueCard(onTap: (c) => _continue(context, ref, c)),
        if (rest) ...[
          SheetRow(
            'Next: ${next.plan.name}',
            'Day ${(split!.current + _daysAhead(split)) % split.days.length + 1} '
                'of ${split.days.length}',
            valueCaption: split.trainedToday
                ? null
                : 'In ${_daysAhead(split)} '
                      '${_daysAhead(split) == 1 ? 'day' : 'days'}',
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
          const SectionHead(
            'Beat last time',
            trailing: Text('kg × reps', style: _muted),
          ),
          for (final (i, r) in next.rows.indexed)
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
          const Display('No plans yet', 60, color: Tokens.accent),
          const SizedBox(height: 8),
          const Text(
            'Pick exercises from the catalogue.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Tokens.accent,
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
        _ContinueCard(onTap: (c) => _continue(context, ref, c)),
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
        const Text(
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
final _quiet = FilledButton.styleFrom(
  backgroundColor: Tokens.control,
  foregroundColor: Tokens.text,
  minimumSize: const Size(44, 44),
  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
);

/// How many days from today to the next day of the split with a plan.
int _daysAhead(TodaySplit split) {
  final n = split.days.length;
  for (var k = 1; k < n; k++) {
    if (split.days[(split.current + k) % n] != null) return k;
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
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                    color: Tokens.accent,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                    color: Tokens.accent,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Offers to carry on the session started earlier today. Shows nothing when
/// there is none.
class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.onTap});

  final void Function(ContinueInfo) onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(continueProvider).value;
    if (c == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Continue ${c.planName}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${c.sets} ${c.sets == 1 ? 'set' : 'sets'} logged today',
                  style: _muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton(
            key: const Key('continue-workout'),
            onPressed: () => onTap(c),
            style: _quiet,
            child: const Text('Continue'),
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

class _Day extends StatelessWidget {
  const _Day({
    required this.letter,
    required this.trained,
    required this.isToday,
    required this.rest,
  });

  final String letter;
  final bool trained;
  final bool isToday;

  /// Today is a rest day of the split.
  final bool rest;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          letter,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isToday ? Tokens.text : Tokens.muted,
          ),
        ),
        const SizedBox(height: 6),
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Tokens.control,
            border: isToday ? Border.all(color: Tokens.text, width: 2) : null,
          ),
          child: trained
              ? const Icon(Icons.check, size: 20, color: Tokens.accent)
              : rest
              ? const Icon(
                  Icons.bedtime_outlined,
                  key: Key('rest-marker'),
                  size: 18,
                  color: Tokens.muted,
                )
              : isToday
              ? const Center(
                  child: Icon(Icons.circle, size: 8, color: Tokens.text),
                )
              : null,
        ),
      ],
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
              : const BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 38,
            child: Text(
              '$number',
              style: const TextStyle(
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
