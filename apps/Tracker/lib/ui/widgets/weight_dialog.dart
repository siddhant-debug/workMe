import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../theme/tokens.dart';

/// Asks for a weight. Returns the number, or null on Cancel.
Future<double?> askWeight(
  BuildContext context, {
  required double initial,
  required bool bodyweight,
}) => showDialog<double>(
  context: context,
  builder: (_) => _WeightDialog(
    title: bodyweight ? 'Extra weight (kg)' : 'Weight (kg)',
    initial: initial,
  ),
);

class _WeightDialog extends StatefulWidget {
  const _WeightDialog({required this.title, required this.initial});

  final String title;
  final double initial;

  @override
  State<_WeightDialog> createState() => _WeightDialogState();
}

class _WeightDialogState extends State<_WeightDialog> {
  late final TextEditingController _c = TextEditingController(
    text: fmtKg(widget.initial),
  );
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    // All selected, so typing replaces the old number.
    _c.selection = TextSelection(baseOffset: 0, extentOffset: _c.text.length);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    final kg = parseKg(_c.text);
    if (kg == null) {
      setState(() => _bad = true);
    } else {
      Navigator.of(context).pop(kg);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        key: const Key('weight-field'),
        controller: _c,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: (_) => setState(() => _bad = false),
        onSubmitted: (_) => _done(),
        decoration: InputDecoration(
          // The dialog has the control colour, so the field is darker.
          fillColor: Tokens.bg,
          errorText: _bad ? 'Enter a number from 0 to 1000.' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('weight-save'),
          onPressed: _done,
          child: const Text('Set'),
        ),
      ],
    );
  }
}
