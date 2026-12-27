import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logic/backup.dart';
import '../logic/format.dart';
import '../logic/stats.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'settings_screen.dart';
import 'widgets/glass_card.dart';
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(todayStatsProvider);
    final now = ref.watch(clockProvider)();
    return stats.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Could not load: $e')),
      data: (s) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_weekdays[now.weekday - 1]}, ${now.day} ${_months[now.month - 1]}',
                      style: const TextStyle(fontSize: 13, color: Tokens.muted),
                    ),
                    const Text(
                      'Today',
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ],
                ),
              ),
              _StreakPill(weeks: s.streak),
              IconButton(
                key: const Key('settings-button'),
                tooltip: 'Settings',
                onPressed: () => _openSettings(context, ref),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
          ),
          _BackupNote(onTap: () => _openSettings(context, ref)),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 0; i < 7; i++)
                _Day(
                  letter: _letters[i],
                  trained: s.daysTrained.contains(i + 1),
                  isToday: now.weekday == i + 1,
                  rest:
                      now.weekday == i + 1 &&
                      (s.split?.rest ?? false) &&
                      !s.split!.trainedToday,
                ),
            ],
          ),
          const SizedBox(height: 16),
          GlassCard(
            radius: 24,
            child: Row(
              children: [
                SizedBox(
                  width: 110,
                  height: 110,
                  child: CustomPaint(
                    painter: _RingsPainter(
                      outer: (s.sessionsThisWeek / weeklySessionGoal).clamp(
                        0,
                        1,
                      ),
                      inner: s.shareAtLeast8 ?? 0,
                    ),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Sessions', Tokens.green),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${s.sessionsThisWeek}/$weeklySessionGoal',
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Flexible(
                            child: Text(
                              ' this week',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      const _Label('Volume', Tokens.coral),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            fmtThousands(s.volume),
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Flexible(
                            child: Text(
                              ' kg',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: Tokens.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        s.shareAtLeast8 == null
                            ? 'No sets logged this week'
                            : '${(s.shareAtLeast8! * 100).round()}% of sets at 8+ reps',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _ContinueCard(onTap: (c) => _continue(context, ref, c)),
          const SizedBox(height: 14),
          GlassCard(
            radius: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  key: const Key('start-workout'),
                  onPressed: () => _start(context, ref, s.next?.plan.id),
                  icon: const Icon(Icons.play_arrow, size: 20),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: Tokens.red,
                    foregroundColor: Colors.white,
                  ),
                  label: Text(
                    s.split?.rest ?? false
                        ? 'Start ${s.next!.plan.name} anyway'
                        : 'Start workout',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (s.split != null) _SplitStrip(split: s.split!),
                if (s.split?.rest ?? false) ...[
                  Text(
                    s.split!.trainedToday ? 'Rest comes next' : 'Rest day',
                    key: const Key('today-title'),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Next: ${s.next!.plan.name}',
                    style: const TextStyle(color: Tokens.muted),
                  ),
                ] else if (s.next == null)
                  const Text(
                    'No plans yet',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.next!.plan.name,
                          key: const Key('today-title'),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Text(
                        'TARGETS TO BEAT',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w700,
                          color: Tokens.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (final r in s.next!.rows) _TargetRow(row: r),
                ],
              ],
            ),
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
      padding: const EdgeInsets.only(top: 14),
      child: GlassCard(
        radius: 24,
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
                    style: const TextStyle(fontSize: 12, color: Tokens.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonal(
              key: const Key('continue-workout'),
              onPressed: () => onTap(c),
              child: const Text('Continue'),
            ),
          ],
        ),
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
      padding: const EdgeInsets.only(top: 12),
      child: InkWell(
        key: const Key('backup-note'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Tokens.coral.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Tokens.coral.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              const Icon(Icons.cloud_off_outlined, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text, style: const TextStyle(fontSize: 13)),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

class _StreakPill extends StatelessWidget {
  const _StreakPill({required this.weeks});

  final int weeks;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Tokens.glassFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Tokens.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.local_fire_department,
            size: 16,
            color: Tokens.coral,
          ),
          const SizedBox(width: 4),
          Text(
            '$weeks week streak',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// The active split's name and its days, today's one marked.
class _SplitStrip extends StatelessWidget {
  const _SplitStrip({required this.split});

  final TodaySplit split;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            split.name,
            style: const TextStyle(fontSize: 12, color: Tokens.muted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < split.days.length; i++)
                Container(
                  key: Key(
                    'split-day-$i${i == split.current ? '-current' : ''}',
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: i == split.current
                        ? Tokens.green.withValues(alpha: 0.22)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: i == split.current
                          ? Tokens.green
                          : Tokens.glassBorder,
                    ),
                  ),
                  child: Text(
                    split.days[i] ?? 'Rest',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: split.days[i] == null ? Tokens.muted : Tokens.soft,
                    ),
                  ),
                ),
            ],
          ),
        ],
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
        const SizedBox(height: 8),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: trained ? Tokens.greenDeep : Tokens.glassFill,
            border: Border.all(
              color: isToday ? Tokens.coral : Tokens.glassBorder,
              width: isToday ? 2 : 1,
            ),
          ),
          child: trained
              ? const Icon(Icons.check, size: 18, color: Tokens.text)
              : rest
              ? const Icon(
                  Icons.bedtime_outlined,
                  key: Key('rest-marker'),
                  size: 18,
                  color: Tokens.muted,
                )
              : isToday
              ? const Center(
                  child: Icon(Icons.circle, size: 8, color: Tokens.coral),
                )
              : null,
        ),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
  );
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.row});

  final TodayRow row;

  @override
  Widget build(BuildContext context) {
    final t = row.target;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Tokens.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  row.last.isEmpty
                      ? 'No previous session'
                      : 'Last: ${fmtSets(row.last, bodyweight: row.bodyweight)}',
                  style: const TextStyle(fontSize: 12, color: Tokens.muted),
                ),
              ],
            ),
          ),
          if (t != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Tokens.greenDeep.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Tokens.green.withValues(alpha: 0.4)),
              ),
              child: Text(
                '${row.bodyweight ? (t.weightKg == 0 ? 'BW' : '+${fmtKg(t.weightKg)}') : fmtKg(t.weightKg)} × ${t.reps}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Tokens.green,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Two rings: sessions this week (outside) and the 8+ rep share (inside).
class _RingsPainter extends CustomPainter {
  _RingsPainter({required this.outer, required this.inner});

  final double outer;
  final double inner;

  void _ring(Canvas canvas, Rect box, double progress, Color color) {
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = Tokens.hairline;
    canvas.drawArc(box, 0, math.pi * 2, false, track);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(box, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(6);
    _ring(canvas, box, outer, Tokens.green);
    _ring(canvas, box.deflate(14), inner, Tokens.coral);
  }

  @override
  bool shouldRepaint(_RingsPainter old) =>
      old.outer != outer || old.inner != inner;
}
