import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database.dart';
import '../logic/format.dart';
import '../logic/lifts_up.dart';
import '../logic/plan_tabs.dart';
import '../logic/stats.dart';
import '../logic/suggestion.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'first_workout_button.dart';
import 'widgets/display.dart';
import 'widgets/empty_page.dart';
import 'widgets/panel_page.dart';
import 'widgets/plan_tabs_row.dart';
import 'widgets/press_shrink.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/segments.dart';
import 'widgets/set_tokens.dart';
import 'widgets/sheen.dart';
import 'widgets/sheet_row.dart';
import 'widgets/swipe_tabs.dart';
import 'widgets/volume_chart.dart';

const _ranges = <String, int>{
  '1W': 7,
  '1M': 30,
  '3M': 90,
  '6M': 182,
  '1Y': 365,
};

/// The range as the hero caption says it.
const _rangeNames = <String, String>{
  '1W': 'This week',
  '1M': 'Past month',
  '3M': 'Past 3 months',
  '6M': 'Past 6 months',
  '1Y': 'Past year',
};

class ProgressView extends ConsumerStatefulWidget {
  const ProgressView({super.key});

  @override
  ConsumerState<ProgressView> createState() => _ProgressViewState();
}

/// The chosen range as one button, with all the ranges in a drop-down.
class _RangeMenu extends StatelessWidget {
  const _RangeMenu({required this.selected, required this.onSelect});

  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('range-menu'),
      tooltip: 'Time range',
      initialValue: selected,
      position: PopupMenuPosition.under,
      onSelected: onSelect,
      itemBuilder: (_) => [
        for (final r in _ranges.keys)
          PopupMenuItem<String>(
            key: Key('range-$r'),
            value: r,
            child: Text(
              r,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: r == selected ? Tokens.accent : Tokens.text,
              ),
            ),
          ),
      ],
      child: Sheen(
        color: Tokens.control,
        radius: Tokens.pill,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.only(left: 16, right: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selected,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Tokens.text,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.expand_more, size: 20, color: Tokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The line that is not there yet: its first dot and a dashed way up.
class _LinePainter extends CustomPainter {
  const _LinePainter(this.dot, this.dash, this.base);

  final Color dot;
  final Color dash;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on 340 × 160 and stretched to the width.
    Offset at(double x, double y) => Offset(x * size.width / 340, y);
    Paint stroke(Color c, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = c;
    canvas
      ..drawLine(at(10, 140), at(330, 140), stroke(base, 2))
      ..drawPath(
        dashes(
          Path()..addPolygon([
            at(20, 120),
            at(120, 96),
            at(220, 70),
            at(320, 30),
          ], false),
        ),
        stroke(dash, 3),
      )
      ..drawCircle(at(20, 120), 9, Paint()..color = dot);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.dot != dot || old.dash != dash || old.base != base;
}

/// An exercise and its sessions inside the chosen range.
typedef _Entry = ({Exercise exercise, List<ExerciseSession> sessions});

/// The overview: every exercise you trained, by body part, or those of one of
/// your plans. A row opens the exercise's own screen.
class _ProgressViewState extends ConsumerState<ProgressView> {
  int? _planId; // null = All
  String _range = '3M';

  /// Whether there is a tile for every lift up, not only the first few.
  bool _allLifts = false;

  /// How many lifts have a tile until asked for the rest.
  static const _fewLifts = 5;

  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _toggleLifts() {
    if (_allLifts) return _closeLifts();
    setState(() => _allLifts = true);
  }

  /// Back to the first few, from the top of the page: fewer tiles would
  /// otherwise leave the page far down among the lists.
  void _closeLifts() {
    if (!_allLifts) return;
    setState(() => _allLifts = false);
    _scroll.jumpTo(0);
  }

  void _choosePlan(int? id) {
    _closeLifts();
    setState(() => _planId = id);
  }

  void _open(Exercise e) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ExerciseDetail(exercise: e, range: _range),
      ),
    );
  }

  static const _title = Display('Progress', 44);

  /// The title, then one line of text where the lists would be.
  Widget _message(String text) =>
      PanelPage(top: _title, sheet: [_emptyText(text)]);

  Widget _emptyText(String text) => Padding(
    padding: const EdgeInsets.only(top: 40),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(color: Tokens.muted),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(progressOverviewProvider);
    final now = ref.watch(clockProvider)();
    return overview.when(
      loading: () => const PanelPage(top: _title, sheet: []),
      error: (e, _) => _message('Could not load progress: $e'),
      data: (all) {
        if (all.isEmpty) {
          return EmptyPage(
            key: const Key('progress-empty'),
            top: _title,
            art: SizedBox(
              height: 160,
              child: CustomPaint(
                painter: _LinePainter(Tokens.accent, Tokens.muted, Tokens.line),
              ),
            ),
            title: 'Your line starts here',
            text:
                'The first workout puts a dot on it. The second shows if you '
                'went up.',
            actions: const [FirstWorkoutButton()],
          );
        }
        final from = now.subtract(Duration(days: _ranges[_range]!));
        final tabs = ref.watch(planTabsProvider).value ?? const <PlanTab>[];
        // Null when All is chosen, or the chosen plan is gone.
        final tab = tabs.where((t) => t.planId == _planId).firstOrNull;
        final shown = <_Entry>[];
        // A plan's exercises come in the plan's order.
        final of = {for (final p in all) p.exercise.id: p};
        for (final p
            in tab == null
                ? all
                : [for (final id in tab.exerciseIds) ?of[id]]) {
          final inRange = [
            for (final s in p.sessions)
              if (!s.date.isBefore(from)) s,
          ];
          if (inRange.isNotEmpty) {
            shown.add((exercise: p.exercise, sessions: inRange));
          }
        }
        // A history that starts inside the range says since when. It counts
        // every exercise of the tab, trained in the range or not.
        final first = [
          for (final p in all)
            if (tab == null || tab.exerciseIds.contains(p.exercise.id))
              for (final s in p.sessions) s.date,
        ].fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
        final span = _range != '1W' && first != null && first.isAfter(from)
            ? 'Since ${first.day} ${months[first.month - 1]}'
            : _rangeNames[_range]!;
        final lists = [
          if (shown.isEmpty)
            _emptyText(
              tab == null
                  ? 'No sessions in this range.'
                  : 'Nothing logged in ${tab.name} in this range.',
            ),
          if (tab == null)
            for (final g in muscleGroups)
              ..._section(g, [
                for (final e in shown)
                  if (muscleGroup(e.exercise.muscle) == g) e,
              ])
          else
            for (var i = 0; i < shown.length; i++)
              _row(shown[i], first: i == 0),
        ];
        final items = [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 18),
            child: PageColumn(
              children: [
                Row(
                  children: [
                    const Expanded(child: Display('Progress', 40)),
                    const SizedBox(width: 12),
                    _RangeMenu(
                      selected: _range,
                      onSelect: (r) => setState(() {
                        _range = r;
                        _allLifts = false;
                      }),
                    ),
                  ],
                ),
                if (PlanTabsRow.shows(tabs)) ...[
                  const SizedBox(height: 16),
                  PlanTabsRow(
                    tabs,
                    selected: tab?.planId,
                    glossy: true,
                    onSelect: _choosePlan,
                  ),
                ],
              ],
            ),
          ),
          if (shown.isNotEmpty) _lifts(shown, span),
          for (final w in lists)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
              child: w,
            ),
        ];
        final page = SafeArea(
          bottom: false,
          child: ListView.builder(
            controller: _scroll,
            // Clears the floating tab bar.
            padding: const EdgeInsets.only(bottom: 120),
            itemCount: items.length,
            itemBuilder: (_, i) => items[i],
          ),
        );
        return SwipeTabs(
          tabs,
          selected: tab?.planId,
          onSelect: _choosePlan,
          child: page,
        );
      },
    );
  }

  static TextStyle get _count =>
      TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Tokens.muted);

  /// How many lifts went up in the chosen plan and range, and a tile for each:
  /// the largest gain first, in the large one.
  Widget _lifts(List<_Entry> shown, String span) {
    final ups = liftsUp([
      for (final e in shown)
        (
          id: e.exercise.id,
          bodyweight: e.exercise.equipment == 'Bodyweight',
          sessions: e.sessions,
        ),
    ]);
    final exercises = {for (final e in shown) e.exercise.id: e.exercise};
    // Half a tile's line, less its padding. Once the widest word no longer fits
    // there, every tile takes the whole line.
    final half =
        (MediaQuery.sizeOf(context).width - 2 * Tokens.cardSide - _tileGap) / 2;
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) / 16 * _widestWord >
        half - 32;
    final tiles = [
      for (final (i, up) in (_allLifts ? ups : ups.take(_fewLifts)).indexed)
        _LiftTile(
          key: Key('hero-lift-${up.id}'),
          exercise: exercises[up.id]!,
          up: up,
          // After the first five the colours start again, without the one of
          // the large tile.
          colours: Tokens.tiles[i == 0 ? 0 : 1 + (i - 1) % 4],
          size: i > 0
              ? 44
              : ups.length > 2 && !stacked
              ? 104
              : 64,
          onTap: () => _open(exercises[up.id]!),
        ),
    ];
    const gap = SizedBox(width: _tileGap, height: _tileGap);
    Widget pair(Widget left, Widget right) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: left),
          gap,
          Expanded(child: right),
        ],
      ),
    );
    // The large tile is as high as the two beside it.
    final beside = stacked
        ? 0
        : tiles.length > 2
        ? 3
        : tiles.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tokens.cardSide),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _summary(ups.length, span, stacked: stacked),
          if (tiles.isNotEmpty && !stacked) gap,
          if (stacked)
            for (final tile in tiles) ...[gap, tile]
          else if (beside == 1)
            tiles[0]
          else if (beside == 2)
            pair(tiles[0], tiles[1])
          else if (beside == 3)
            pair(
              tiles[0],
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[1]),
                  gap,
                  Expanded(child: tiles[2]),
                ],
              ),
            ),
          for (
            var i = stacked ? tiles.length : beside;
            i < tiles.length;
            i += 2
          ) ...[
            gap,
            // The last one alone takes the whole line.
            i + 1 < tiles.length ? pair(tiles[i], tiles[i + 1]) : tiles[i],
          ],
        ],
      ),
    );
  }

  static const _tileGap = 8.0;

  /// The widest word of the built-in exercise names, "skullcrusher", in the
  /// tile's name style at normal text size.
  static const _widestWord = 97.0;

  /// The card above the tiles: the range, the number of lifts up and a button
  /// for the tiles not shown. When [stacked], the button goes below, so that
  /// the number keeps the whole width.
  Widget _summary(int count, String span, {required bool stacked}) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          span,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        Display(
          count == 0
              ? 'No lifts up yet'
              : count == 1
              ? '1 lift up'
              : '$count lifts up',
          52,
          textKey: const Key('lifts-up'),
        ),
      ],
    );
    final button = count > _fewLifts ? _seeAll(count) : null;
    return Sheen(
      key: const Key('lifts-card'),
      color: Tokens.hero,
      radius: Tokens.cardRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 15),
        child: OnHero(
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text,
                    if (button != null) ...[const SizedBox(height: 8), button],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: text),
                    if (button != null) ...[const SizedBox(width: 8), button],
                  ],
                ),
        ),
      ),
    );
  }

  Widget _seeAll(int count) => PressShrink(
    builder: (states) => FilledButton(
      key: const Key('see-all'),
      statesController: states,
      onPressed: _toggleLifts,
      style: FilledButton.styleFrom(
        backgroundColor: Tokens.deep,
        foregroundColor: Tokens.text,
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.only(left: 16, right: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _allLifts ? 'Fewer' : 'All $count',
            semanticsLabel: _allLifts
                ? 'Show fewer lifts'
                : 'See all $count lifts',
          ),
          const SizedBox(width: 2),
          Icon(_allLifts ? Icons.expand_less : Icons.expand_more, size: 20),
        ],
      ),
    ),
  );

  /// The lifts of one body part, under its name.
  List<Widget> _section(String group, List<_Entry> rows) {
    if (rows.isEmpty) return const [];
    return [
      Padding(
        key: Key('section-${group.toLowerCase()}'),
        padding: const EdgeInsets.only(top: 14),
        child: SectionHead(
          group,
          trailing: Text(
            rows.length == 1 ? '1 exercise' : '${rows.length} exercises',
            style: _count,
          ),
        ),
      ),
      for (final row in rows) _row(row),
    ];
  }

  /// One exercise: name, estimated 1RM, the best set and, with two sessions or
  /// more, the change.
  Widget _row(_Entry entry, {bool first = false}) {
    final e = entry.exercise;
    final bw = e.equipment == 'Bodyweight';
    final sets = [for (final s in entry.sessions) ...s.sets];
    final oneRm = bestOneRepMax(sets);
    final change = entry.sessions.length < 2
        ? null
        : _changeText(entry.sessions);
    return SheetRow(
      e.name,
      bw || oneRm <= 0
          ? '${sets.length} ${sets.length == 1 ? 'set' : 'sets'}'
          : '1RM ${fmtKg((oneRm * 2).round() / 2)} kg',
      key: Key('progress-row-${e.id}'),
      value: fmtSet(bestSet(sets)!, bodyweight: bw),
      valueSize: 20,
      valueColor: Tokens.text,
      valueCaption: change,
      // Only a gain stands out.
      valueCaptionColor: change != null && change.startsWith('+')
          ? Tokens.accent
          : null,
      onTap: () => _open(e),
      first: first,
    );
  }
}

/// The change of the best set over the range: "+5 kg", or at the same weight
/// "+3 reps" or "same". Needs two sessions.
String _changeText(List<ExerciseSession> sessions) {
  final first = bestSet(sessions.first.sets)!;
  final last = bestSet(sessions.last.sets)!;
  final kg = roundKg(last.weightKg - first.weightKg);
  return kg != 0 ? fmtChange(kg: kg) : fmtChange(reps: last.reps - first.reps);
}

/// One lift that went up: how much, its name and its sets. A tap opens the
/// exercise's own screen.
class _LiftTile extends StatelessWidget {
  const _LiftTile({
    super.key,
    required this.exercise,
    required this.up,
    required this.colours,
    required this.size,
    required this.onTap,
  });

  final Exercise exercise;
  final LiftUp up;
  final TileColours colours;

  /// The font size of the number. It shrinks to the tile's width.
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bw = exercise.equipment == 'Bodyweight';
    // "+5 kg": the number is large, the unit small.
    final space = up.change.lastIndexOf(' ');
    final name = TextStyle(
      fontSize: 16,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: colours.text,
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        // The fill hides the ink, so the tile shrinks while pressed.
        child: PressShrink(
          builder: (states) => InkWell(
            statesController: states,
            onTap: onTap,
            borderRadius: BorderRadius.circular(Tokens.cardRadius),
            child: Sheen(
              color: colours.fill,
              radius: Tokens.cardRadius,
              child: Container(
                constraints: const BoxConstraints(minHeight: 112),
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            up.change.substring(0, space),
                            // Already large, so it grows less than the rest.
                            textScaler: MediaQuery.textScalerOf(
                              context,
                            ).clamp(maxScaleFactor: 1.3),
                            style: TextStyle(
                              fontSize: size,
                              height: 1,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.045 * size,
                              color: colours.text,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            up.change.substring(space + 1),
                            style: name.copyWith(fontSize: size > 44 ? 20 : 16),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(exercise.name, style: name),
                        Text(
                          '${fmtSet(up.before, bodyweight: bw)} → '
                          '${fmtSet(up.after, bodyweight: bw)}',
                          style: name.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: colours.small,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One exercise: the next target on top, the volume of each session in the
/// range, then every past session.
class _ExerciseDetail extends ConsumerStatefulWidget {
  const _ExerciseDetail({required this.exercise, required this.range});

  final Exercise exercise;
  final String range;

  @override
  ConsumerState<_ExerciseDetail> createState() => _ExerciseDetailState();
}

class _ExerciseDetailState extends ConsumerState<_ExerciseDetail> {
  late String _range = widget.range;

  @override
  Widget build(BuildContext context) {
    final e = widget.exercise;
    final async = ref.watch(exerciseSessionsProvider(e.id));
    final now = ref.watch(clockProvider)();
    final all = async.value;
    final days = _ranges[_range]!;
    final from = now.subtract(Duration(days: days));
    final inRange = [
      for (final s in all ?? const <ExerciseSession>[])
        if (!s.date.isBefore(from)) s,
    ];
    final bw = e.equipment == 'Bodyweight';
    final step = stepForEquipment(e.equipment);
    final prefs = ref.watch(prefsProvider).value ?? const AppPrefs();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            _header(e, step),
            if (async.hasError) _inset(Text('Could not load: ${async.error}')),
            if (all != null && all.isNotEmpty) ...[
              _inset(side: Tokens.cardSide, _nextCard(all, prefs, step, bw)),
              _inset(side: Tokens.cardSide, top: 8, _volume(inRange, bw)),
              _inset(
                side: Tokens.cardSide,
                top: 8,
                Segments<String>(
                  values: _ranges.keys.toList(),
                  selected: _range,
                  label: (r) => r,
                  glossy: true,
                  onSelect: (r) => setState(() => _range = r),
                ),
              ),
              ..._history(all, now, bw),
            ],
          ],
        ),
      ),
    );
  }

  Widget _inset(Widget child, {double top = 0, double side = Tokens.side}) =>
      Padding(padding: EdgeInsets.fromLTRB(side, top, side, 0), child: child);

  Widget _header(Exercise e, double step) {
    // "Chest, dumbbell", but "EZ bar" and "Smith machine" keep their capitals.
    final equipment =
        e.equipment.startsWith('EZ') || e.equipment.startsWith('Smith')
        ? e.equipment
        : e.equipment.toLowerCase();
    final small = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: Tokens.muted,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tokens.cardSide, 12, Tokens.side, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const RoundBackButton(key: Key('detail-back')),
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text('${e.muscle}, $equipment', style: small),
                    Text('Step ${fmtKg(step)} kg', style: small),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: Tokens.side - Tokens.cardSide),
            child: Text(
              e.name,
              key: const Key('detail-title'),
              style: const TextStyle(
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -1.26,
                height: 1.05,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// What to lift next, why, and the best set so far.
  Widget _nextCard(
    List<ExerciseSession> all,
    AppPrefs prefs,
    double step,
    bool bw,
  ) {
    final last = all.last.sets;
    final target = prefs.target(last, step)!;
    final best = bestSet([for (final s in all) ...s.sets])!;
    // Heavier than last time: the top of the range was reached. The reps
    // cannot say so, as the lowest and top reps may be the same.
    final hitTop = last.every((s) => s.weightKg < target.weightKg);
    final lastWeight = hitTop ? target.weightKg - step : target.weightKg;
    String reps(int n) => '$n ${n == 1 ? 'rep' : 'reps'}';
    const small = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
    // The same as the large tile on Progress.
    final colours = Tokens.tiles.first;
    return Sheen(
      key: const Key('next-card'),
      color: colours.fill,
      radius: Tokens.cardRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colours.text),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  const Text('Next target', style: small),
                  Text('Best ${fmtSet(best, bodyweight: bw)}', style: small),
                ],
              ),
              const SizedBox(height: 2),
              Display(
                '${fmtLoad(target.weightKg, bodyweight: bw)} × ${target.reps}',
                62,
                textKey: const Key('next-target'),
              ),
              const SizedBox(height: 6),
              Text(
                hitTop
                    ? 'You hit ${prefs.sets} × ${prefs.repsHigh} at '
                          '${fmtLoad(lastWeight, bodyweight: bw)}. '
                          'Add ${fmtKg(step)} kg and restart at '
                          '${reps(prefs.repsLow)}.'
                    : 'Keep ${fmtLoad(lastWeight, bodyweight: bw)} and aim for '
                          '${reps(prefs.repsHigh)} on every set.',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The volume of each session in the range and the change since the first
  /// one. Bodyweight sets store only the added weight, so those exercises
  /// count reps.
  Widget _volume(List<ExerciseSession> inRange, bool bw) {
    double amount(ExerciseSession s) => bw
        ? s.sets.fold(0, (a, set) => a + set.reps).toDouble()
        : volumeKg(s.sets);
    const small = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);

    Widget? change;
    if (inRange.length > 1 && amount(inRange.first) > 0) {
      final first = amount(inRange.first);
      final percent = ((amount(inRange.last) - first) / first * 100).round();
      final d = inRange.first.date;
      final since = '${d.day} ${months[d.month - 1]}';
      change = Text(
        percent == 0
            ? 'Same as $since'
            : '${percent > 0 ? '+' : '−'}${percent.abs()}% since $since',
        key: const Key('volume-change'),
        style: small.copyWith(
          fontWeight: FontWeight.w700,
          color: percent == 0
              ? Tokens.onHero
              : Tokens.onCard(
                  percent > 0 ? Tokens.heroAccent : Tokens.down,
                  min: 4.5,
                ),
        ),
      );
    }

    return Sheen(
      key: const Key('volume-card'),
      color: Tokens.hero,
      radius: Tokens.cardRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
        child: OnHero(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(bw ? 'Total reps' : 'Total volume, kg', style: small),
                  ?change,
                ],
              ),
              const SizedBox(height: 10),
              if (inRange.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Text(
                    'No sessions in this range.',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                VolumeChart(
                  key: const Key('progress-chart'),
                  points: [for (final s in inRange) (s.date, amount(s))],
                  format: fmtThousands,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Every session of the exercise, newest first, whatever range is chosen.
  List<Widget> _history(List<ExerciseSession> all, DateTime today, bool bw) {
    // "Fri 11 Dec", with the year when it is not this one.
    String date(DateTime d) =>
        d.year == today.year ? fmtDayDate(d) : '${fmtDayDate(d)} ${d.year}';
    // Bodyweight sets store only the added weight, so a 1RM from them would
    // be far too low.
    final oneRm = bw ? 0.0 : bestOneRepMax([for (final s in all) ...s.sets]);
    return [
      Padding(
        key: const Key('history-card'),
        padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            const Text('Past sessions', style: SectionHead.style),
            if (oneRm > 0)
              Text(
                '1RM about ${fmtKg((oneRm * 2).round() / 2)} kg',
                style: _ProgressViewState._count,
              ),
          ],
        ),
      ),
      for (final s in all.reversed)
        _inset(
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Tokens.line, width: 1.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      date(s.date),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // The session's volume; none for bodyweight alone.
                    if (volumeKg(s.sets) > 0)
                      Text(
                        '${fmtThousands(volumeKg(s.sets))} kg',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Tokens.accent,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 9),
                SetTokens(s.sets, bodyweight: bw),
              ],
            ),
          ),
        ),
    ];
  }
}
