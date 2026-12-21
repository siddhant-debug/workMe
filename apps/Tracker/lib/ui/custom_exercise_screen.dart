import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../data/muscles.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'widgets/body_diagram.dart';

const _equipment = [
  'Barbell',
  'Dumbbell',
  'Machine',
  'Cable',
  'Smith machine',
  'Bodyweight',
  'Other',
];

/// Makes an exercise of the user's own. Pops with the new exercise's id.
class CustomExerciseScreen extends ConsumerStatefulWidget {
  const CustomExerciseScreen({super.key});

  @override
  ConsumerState<CustomExerciseScreen> createState() =>
      _CustomExerciseScreenState();
}

class _CustomExerciseScreenState extends ConsumerState<CustomExerciseScreen> {
  final _name = TextEditingController();
  ExerciseCategory _category = ExerciseCategory.push;
  String _equip = _equipment.first;
  final _main = <Muscle>[];
  final _helping = <Muscle>[];
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => _name.text.trim().isNotEmpty && _main.isNotEmpty;

  /// Tap once: main muscle. Again: helping. Again: not used.
  void _cycle(Muscle m) {
    setState(() {
      if (_main.contains(m)) {
        _main.remove(m);
        _helping.add(m);
      } else if (_helping.contains(m)) {
        _helping.remove(m);
      } else {
        _main.add(m);
      }
    });
  }

  Future<void> _save() async {
    final db = await ref.read(databaseProvider.future);
    if (await db.exerciseNameTaken(_name.text)) {
      if (mounted) {
        setState(() => _error = 'An exercise with that name already exists.');
      }
      return;
    }
    final id = await db.addCustomExercise(
      name: _name.text,
      category: _category,
      equipment: _equip,
      muscles: (primary: List.of(_main), secondary: List.of(_helping)),
    );
    ref.invalidate(catalogueProvider);
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Your own exercise'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          TextField(
            key: const Key('custom-name'),
            controller: _name,
            onChanged: (_) => setState(() => _error = null),
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Exercise name',
              errorText: _error,
              filled: true,
              fillColor: Tokens.glassFill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(20),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          _title('Day'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final c in ExerciseCategory.values)
                _chip(
                  key: Key('custom-category-${c.name}'),
                  label: c.name[0].toUpperCase() + c.name.substring(1),
                  selected: _category == c,
                  onTap: () => setState(() => _category = c),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _title('Equipment'),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final e in _equipment)
                _chip(
                  key: Key('custom-equipment-$e'),
                  label: e,
                  selected: _equip == e,
                  onTap: () => setState(() => _equip = e),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _title('Muscles'),
          const SizedBox(height: 4),
          const Text(
            'Tap a muscle once for main, twice for helping, three times to '
            'clear it.',
            style: TextStyle(fontSize: 12, color: Tokens.muted),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 300,
            child: BodyDiagram(primary: _main, secondary: _helping),
          ),
          const SizedBox(height: 12),
          for (final part in BodyPart.values) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(
                part.label.toUpperCase(),
                style: const TextStyle(
                  color: Tokens.muted,
                  fontSize: 11,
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
                  if (m.part == part) _muscleChip(m),
              ],
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: FilledButton(
            key: const Key('custom-save'),
            onPressed: _canSave ? _save : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: Tokens.red,
              foregroundColor: Colors.white,
            ),
            child: const Text(
              'Save exercise',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }

  Widget _muscleChip(Muscle m) {
    final main = _main.contains(m);
    final helping = _helping.contains(m);
    return ChoiceChip(
      key: Key('custom-muscle-${m.name}'),
      label: Text(m.label),
      selected: main || helping,
      onSelected: (_) => _cycle(m),
      selectedColor: main ? Tokens.coral : Tokens.green,
      labelStyle: TextStyle(
        color: main || helping ? const Color(0xFF04110A) : Tokens.soft,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => ChoiceChip(
    key: key,
    label: Text(label),
    selected: selected,
    onSelected: (_) => onTap(),
    selectedColor: Tokens.green,
    labelStyle: TextStyle(
      color: selected ? const Color(0xFF04110A) : Tokens.soft,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget _title(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      color: Tokens.muted,
    ),
  );
}
