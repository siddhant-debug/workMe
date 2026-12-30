import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/muscles.dart';
import '../db/database.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/body_diagram.dart';
import 'widgets/day_picker.dart';
import 'widgets/muscle_map.dart';
import 'widgets/panel_page.dart';
import 'widgets/pushed_top.dart';
import 'widgets/section_head.dart';
import 'widgets/segments.dart';
import 'widgets/swipe_tabs.dart';

/// A sheet for one exercise: the body diagram with its muscles coloured, and
/// the main and helping muscles listed.
Future<void> showMuscleSheet(BuildContext context, String exerciseName) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Tokens.bg,
    showDragHandle: true,
    builder: (_) => _MuscleSheet(name: exerciseName),
  );
}

class _MuscleSheet extends StatelessWidget {
  const _MuscleSheet({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final info = muscleInfo(name);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Tokens.side, 0, Tokens.side, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHead(name),
            const SizedBox(height: 4),
            SizedBox(
              height: 330,
              child: BodyDiagram(
                primary: info.primary,
                secondary: info.secondary,
              ),
            ),
            const SizedBox(height: 12),
            if (info.primary.isEmpty)
              Text(
                'No muscle details for this exercise yet.',
                style: TextStyle(color: Tokens.muted),
              )
            else ...[
              _Legend(
                title: 'Main muscles',
                color: Tokens.accent,
                muscles: info.primary,
              ),
              if (info.secondary.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Legend(
                  title: 'Helping muscles',
                  color: Tokens.helping,
                  muscles: info.secondary,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.title,
    required this.color,
    required this.muscles,
  });

  final String title;
  final Color color;
  final List<Muscle> muscles;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // The same fill and accent outline as on the figure.
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: Tokens.accent, width: 2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final m in muscles)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Tokens.control,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(m.label, style: const TextStyle(fontSize: 14)),
              ),
          ],
        ),
      ],
    );
  }
}

/// The side [part] is first seen from, and whether it has muscles on both.
List<BodySide> _sidesOf(BodyPart part) => [
  for (final s in BodySide.values)
    if (Muscle.values.any((m) => m.part == part && m.side == s)) s,
];

/// One body part at a time, enlarged, with its muscles named. Choosing one
/// lists the exercises that train it.
class MuscleGuideScreen extends ConsumerStatefulWidget {
  const MuscleGuideScreen({super.key});

  @override
  ConsumerState<MuscleGuideScreen> createState() => _MuscleGuideScreenState();
}

class _MuscleGuideScreenState extends ConsumerState<MuscleGuideScreen> {
  /// Null shows every muscle group.
  BodyPart? _part;
  BodySide _side = BodySide.front;
  Muscle? _selected;

  void _showPart(BodyPart? part) {
    final sides = part == null ? BodySide.values : _sidesOf(part);
    setState(() {
      _part = part;
      if (!sides.contains(_side)) _side = sides.first;
      _selected = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalogue = ref.watch(catalogueProvider).value ?? const <Exercise>[];
    final part = _part;
    final tab = part == null ? null : part.index + 1;
    // The swipe takes tabs with ids, and null is "All", the first of them.
    final tabs = [
      for (final p in BodyPart.values)
        (planId: p.index + 1, name: p.label, exerciseIds: const <int>[]),
    ];
    final page = Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const PushedTop('Muscle guide'),
        sheet: [
          DayPicker(
            ['All', for (final p in BodyPart.values) p.label],
            keyPrefix: 'guide-group',
            selected: tab ?? 0,
            onSelect: (i) =>
                _showPart(i == 0 ? null : BodyPart.values[i - 1]),
          ),
          const SizedBox(height: 12),
          Segments<BodySide>(
            values: BodySide.values,
            selected: _side,
            label: (s) => s == BodySide.front ? 'Front' : 'Back',
            keyOf: (s) => Key('guide-side-${s.name}'),
            onSelect: (s) => setState(() {
              if (s != _side) _selected = null;
              _side = s;
            }),
          ),
          const SizedBox(height: 12),
          MuscleMap(
            part: part,
            onPart: _showPart,
            side: _side,
            selected: _selected,
            onSelect: (m) =>
                setState(() => _selected = _selected == m ? null : m),
          ),
          const SizedBox(height: 12),
          _MuscleCard(
            muscle: _selected,
            catalogue: catalogue,
            hint: part == null
                ? 'Tap a muscle group to see its muscles.'
                : !_sidesOf(part).contains(_side)
                ? 'No ${part.label.toLowerCase()} muscles on this side.'
                : 'Tap a muscle to see which exercises train it.',
          ),
        ],
      ),
    );
    return SwipeTabs(
      tabs,
      selected: tab,
      onSelect: (i) => _showPart(i == null ? null : BodyPart.values[i - 1]),
      child: page,
    );
  }
}

/// The chosen muscle's name and the names of the exercises that train it.
class _MuscleCard extends StatelessWidget {
  const _MuscleCard({
    required this.muscle,
    required this.catalogue,
    required this.hint,
  });

  /// Shown while no muscle is chosen.
  final String hint;

  final Muscle? muscle;
  final List<Exercise> catalogue;

  @override
  Widget build(BuildContext context) {
    final m = muscle;
    final quiet = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w500,
      color: Tokens.muted,
    );
    final main = <String>[];
    final helping = <String>[];
    if (m != null) {
      for (final e in catalogue) {
        final info = muscleInfo(e.name);
        if (info.primary.contains(m)) {
          main.add(e.name);
        } else if (info.secondary.contains(m)) {
          helping.add(e.name);
        }
      }
    }
    List<Widget> rows(List<String> names) => [
      for (final n in names)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            n,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ),
    ];
    return Container(
      key: const Key('guide-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: Tokens.control,
        borderRadius: BorderRadius.circular(24),
      ),
      child: m == null
          ? Text(
              hint,
              textAlign: TextAlign.center,
              style: quiet,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHead(m.label),
                if (main.isEmpty && helping.isEmpty)
                  Text('No exercise for this muscle yet.', style: quiet),
                ...rows(main),
                if (helping.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Also helps in', style: quiet),
                  ...rows(helping),
                ],
              ],
            ),
    );
  }
}
