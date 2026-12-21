import 'package:flutter/material.dart';

import '../data/muscles.dart';
import '../theme/tokens.dart';
import 'widgets/body_diagram.dart';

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
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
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
                color: Tokens.coral,
                muscles: info.primary,
              ),
              if (info.secondary.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Legend(
                  title: 'Helping muscles',
                  color: Tokens.green,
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
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Tokens.muted,
              ),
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
                  color: Tokens.glassFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Tokens.glassBorder),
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
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.chevron_left),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Muscle guide',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: _selected == null ? Tokens.muted : Tokens.coral,
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (final part in BodyPart.values) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  part.label.toUpperCase(),
                  style: const TextStyle(
                    color: Tokens.muted,
                    fontSize: 12,
                    letterSpacing: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final m in Muscle.values)
                    if (m.part == part)
                      ChoiceChip(
                        key: Key('guide-chip-${m.name}'),
                        label: Text(m.label),
                        selected: _selected == m,
                        onSelected: (_) =>
                            setState(() => _selected = _selected == m ? null : m),
                      ),
                ],
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    );
  }
}
