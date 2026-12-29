import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import '../../theme/tokens.dart';
import 'panel_page.dart';

/// The days to choose from, on one line that slides sideways. The chosen one
/// is filled and kept in view.
class DayPicker extends StatefulWidget implements SpansPage {
  const DayPicker(
    this.days, {
    super.key,
    required this.selected,
    required this.onSelect,
    this.done,
    this.keyPrefix = 'split-day',
    this.onHero = false,
  });

  /// Drawn on a hero-coloured card.
  final bool onHero;

  /// Each name's key is this, then its place.
  final String keyPrefix;

  /// Null is a rest day, which cannot be picked.
  final List<String?> days;

  /// Null when what is shown is not one of [days].
  final int? selected;

  /// The day trained today, which gets a tick.
  final int? done;
  final ValueChanged<int> onSelect;

  @override
  State<DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<DayPicker> {
  final _scroll = ScrollController();
  final _chosen = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A new screen size or text size moves the chosen day, so look again.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _show();
  }

  @override
  void didUpdateWidget(DayPicker old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _show();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _show() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _chosen.currentContext?.findRenderObject();
      if (box == null || !_scroll.hasClients) return;
      // Only this line scrolls, not the page around it, and the chosen day
      // stays out of the margins. The start of the name wins when it is wider
      // than the line.
      final viewport = RenderAbstractViewport.of(box);
      final room = (Offset.zero & (box as RenderBox).size).inflate(Tokens.side);
      double at(double alignment) =>
          viewport.getOffsetToReveal(box, alignment, rect: room).offset;
      final position = _scroll.position;
      position.jumpTo(
        math
            .min(math.max(position.pixels, at(1)), at(0))
            .clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  Widget _day(int i, String? name) {
    final selected = i == widget.selected;
    final accent = widget.onHero ? Tokens.heroAccent : Tokens.accent;
    final color = selected
        ? (widget.onHero ? Tokens.hero : Tokens.bg)
        : name == null
        ? (widget.onHero ? Tokens.onHero : Tokens.soft)
        : accent;
    return Semantics(
      button: name != null,
      selected: selected,
      child: InkWell(
        key: selected ? _chosen : null,
        onTap: name == null ? null : () => widget.onSelect(i),
        borderRadius: BorderRadius.circular(Tokens.pill),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? accent : null,
            borderRadius: BorderRadius.circular(Tokens.pill),
            border: Border.all(
              color: selected
                  ? accent
                  : name == null
                  ? Colors.transparent
                  : accent.withValues(alpha: 0.4),
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              if (i == widget.done) ...[
                Icon(
                  Icons.check,
                  size: 18,
                  color: color,
                  semanticLabel: 'Done today',
                ),
                const SizedBox(width: 6),
              ],
              Text(
                name ?? 'Rest',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _scroll,
    scrollDirection: Axis.horizontal,
    // The page margin scrolls with the chips.
    padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
    child: Row(
      children: [
        for (final (i, name) in widget.days.indexed)
          Padding(
            key: Key(
              '${widget.keyPrefix}-$i'
              '${i == widget.selected ? '-current' : ''}',
            ),
            // The gap stays outside the box that is scrolled into view.
            padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
            child: _day(i, name),
          ),
      ],
    ),
  );
}
