import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/exercise_catalogue.dart';
import '../data/file_tools.dart';
import '../data/muscles.dart';
import '../logic/helping_muscles.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'save_failed.dart';
import 'widgets/body_diagram.dart';
import 'widgets/panel_page.dart';
import 'widgets/pushed_top.dart';

const _equipment = [
  'Barbell',
  'Dumbbell',
  'Machine',
  'Cable',
  'Smith machine',
  'Bodyweight',
  'Other',
];

/// The database still files each exercise under push, pull or legs. It is
/// worked out from the main muscle, so the user is not asked.
ExerciseCategory _categoryFor(Muscle m) => switch (m.part) {
  BodyPart.legs => ExerciseCategory.legs,
  BodyPart.back => ExerciseCategory.pull,
  BodyPart.shoulders when m == Muscle.rearDelt => ExerciseCategory.pull,
  BodyPart.arms
      when m != Muscle.tricepsLong &&
          m != Muscle.tricepsLateral &&
          m != Muscle.tricepsMedial =>
    ExerciseCategory.pull,
  _ => ExerciseCategory.push,
};

/// Makes an exercise of the user's own. Pops with the new exercise's id.
class CustomExerciseScreen extends ConsumerStatefulWidget {
  const CustomExerciseScreen({super.key});

  @override
  ConsumerState<CustomExerciseScreen> createState() =>
      _CustomExerciseScreenState();
}

class _CustomExerciseScreenState extends ConsumerState<CustomExerciseScreen> {
  final _name = TextEditingController();
  String _equip = _equipment.first;
  final _main = <Muscle>[];
  final _helping = <Muscle>[];
  String? _error;
  bool _busy = false;

  /// Once the user changes the helping muscles, they are not refilled.
  bool _helpingTouched = false;

  /// The muscle drop-down that is open: 'main', 'helping' or none.
  String? _open;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _canSave => _name.text.trim().isNotEmpty && _main.isNotEmpty;

  /// What is still needed before Save works, or null.
  String? get _missing {
    final noName = _name.text.trim().isEmpty;
    if (noName && _main.isEmpty) return 'Add a name and a main muscle to save.';
    if (noName) return 'Add a name to save.';
    if (_main.isEmpty) return 'Pick a main muscle to save.';
    return null;
  }

  /// Ticks or unticks [m]. A muscle is main or helping, never both.
  void _toggle(Muscle m, List<Muscle> list, List<Muscle> other) {
    setState(() {
      if (!list.remove(m)) {
        other.remove(m);
        list.add(m);
      }
      if (identical(list, _helping)) {
        _helpingTouched = true;
      } else if (!_helpingTouched) {
        _helping
          ..clear()
          ..addAll(suggestedHelping(_main));
      }
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    final tools = ref.read(fileToolsProvider);
    // Outlives this screen, which may be left before the save ends.
    final container = ProviderScope.containerOf(context);
    try {
      final db = await ref.read(databaseProvider.future);
      if (await db.exerciseNameTaken(_name.text)) {
        _busy = false;
        if (mounted) {
          setState(() => _error = 'An exercise with that name already exists.');
        }
        return;
      }
      final id = await db.addCustomExercise(
        name: _name.text,
        category: _categoryFor(_main.first),
        equipment: _equip,
        muscles: (primary: List.of(_main), secondary: List.of(_helping)),
      );
      container.invalidate(catalogueProvider);
      if (mounted) Navigator.of(context).pop(id);
    } catch (e, stack) {
      _busy = false;
      await saveFailed(messenger, tools, e, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final missing = _missing;
    return Scaffold(
      body: PanelPage(
        bottomInset: 24,
        top: const PushedTop('Your own exercise'),
        sheet: [
          TextField(
            key: const Key('custom-name'),
            controller: _name,
            onChanged: (_) => setState(() => _error = null),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: 'Exercise name',
              errorText: _error,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 16),
          _title('Equipment'),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: const Key('custom-equipment'),
            initialValue: _equip,
            isExpanded: true,
            dropdownColor: Tokens.control,
            items: [
              for (final e in _equipment)
                DropdownMenuItem(value: e, child: Text(e)),
            ],
            onChanged: (e) => setState(() => _equip = e ?? _equip),
          ),
          const SizedBox(height: 16),
          _title('Main muscle'),
          const SizedBox(height: 6),
          _muscleDropdown('main', 'Choose', _main, _helping),
          const SizedBox(height: 16),
          _title('Helping muscles (optional)'),
          const SizedBox(height: 6),
          _muscleDropdown('helping', 'None', _helping, _main),
          if (!_helpingTouched && _helping.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Filled in for you. Change if needed.',
                style: TextStyle(fontSize: 14, color: Tokens.muted),
              ),
            ),
          const SizedBox(height: 16),
          SizedBox(
            height: 300,
            child: BodyDiagram(primary: _main, secondary: _helping),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tokens.side, 8, Tokens.side, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (missing != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    missing,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: Tokens.muted,
                    ),
                  ),
                ),
              FilledButton(
                key: const Key('custom-save'),
                onPressed: _canSave ? _save : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(58),
                  textStyle: const TextStyle(
                    fontFamily: Tokens.font,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: const Text('Save exercise'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A drop-down where several muscles can be ticked. It opens inside the
  /// page and stays open until the field is tapped again.
  Widget _muscleDropdown(
    String id,
    String empty,
    List<Muscle> list,
    List<Muscle> other,
  ) {
    final open = _open == id;
    return Column(
      children: [
        InkWell(
          key: Key('custom-$id'),
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            FocusScope.of(context).unfocus();
            setState(() => _open = open ? null : id);
          },
          child: InputDecorator(
            decoration: InputDecoration(
              suffixIcon: Icon(
                open ? Icons.arrow_drop_up : Icons.arrow_drop_down,
              ),
            ),
            child: Text(
              list.isEmpty ? empty : list.map((m) => m.label).join(', '),
              style: TextStyle(
                fontSize: 16,
                color: list.isEmpty ? Tokens.muted : null,
              ),
            ),
          ),
        ),
        if (open)
          for (final part in BodyPart.values)
            for (final m in Muscle.values)
              if (m.part == part)
                CheckboxListTile(
                  key: Key('custom-$id-${m.name}'),
                  dense: true,
                  value: list.contains(m),
                  // The same two looks as on the body figure.
                  activeColor: id == 'main' ? Tokens.accent : Tokens.helping,
                  checkColor: id == 'main'
                      ? Tokens.bg
                      : Tokens.contrast(Tokens.accent, Tokens.helping) >= 3
                      ? Tokens.accent
                      : Tokens.text,
                  side: list.contains(m)
                      ? BorderSide(color: Tokens.accent, width: 2)
                      : null,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (_) => _toggle(m, list, other),
                  title: Text(m.label, style: const TextStyle(fontSize: 15)),
                  secondary: Text(
                    part.label,
                    style: TextStyle(fontSize: 14, color: Tokens.muted),
                  ),
                ),
      ],
    );
  }

  Widget _title(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: Tokens.muted,
    ),
  );
}
