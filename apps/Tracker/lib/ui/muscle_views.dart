import 'package:flutter/material.dart';

import '../data/muscles.dart';
import '../theme/tokens.dart';
import 'widgets/body_diagram.dart';
import 'widgets/panel_page.dart';
import 'widgets/pushed_top.dart';
import 'widgets/section_head.dart';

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
              const Text(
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
                  color: Tokens.hero,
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
            // The same fill and lime outline as on the figure.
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

/// Every muscle on one figure. Tap a name to see where it sits.
class MuscleGuideScreen extends StatefulWidget {
  const MuscleGuideScreen({super.key});

  @override
  State<MuscleGuideScreen> createState() => _MuscleGuideScreenState();
}

class _MuscleGuideScreenState extends State<MuscleGuideScreen> {
  Muscle? _selected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const PushedTop('Muscle guide'),
        sheet: [
          SizedBox(
            height: 340,
            child: BodyDiagram(
              primary: _selected == null ? const [] : [_selected!],
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              _selected?.label ?? 'Tap a muscle to see where it is',
              key: const Key('guide-selected'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: _selected == null ? Tokens.muted : Tokens.accent,
              ),
            ),
          ),
          const SizedBox(height: 16),
          for (final part in BodyPart.values) ...[
            SectionHead(part.label),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final m in Muscle.values)
                  if (m.part == part)
                    ChoiceChip(
                      key: Key('guide-chip-${m.name}'),
                      label: Text(m.label),
                      selected: _selected == m,
                      // Looks like the segments: light when chosen.
                      showCheckmark: false,
                      backgroundColor: Tokens.control,
                      selectedColor: Tokens.text,
                      side: BorderSide.none,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 12,
                      ),
                      labelStyle: TextStyle(
                        fontFamily: Tokens.font,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: _selected == m ? Tokens.bg : Tokens.muted,
                      ),
                      onSelected: (_) => setState(
                        () => _selected = _selected == m ? null : m,
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }
}
