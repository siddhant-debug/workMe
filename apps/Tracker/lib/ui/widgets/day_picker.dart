import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import '../../theme/tokens.dart';
import 'panel_page.dart';
import 'press_shrink.dart';
import 'sheen.dart';

/// The names to choose from, on one line that slides sideways. The chosen one
/// is filled and kept in view.
class DayPicker extends StatefulWidget implements SpansPage {
  const DayPicker(
    this.days, {
    super.key,
    required this.selected,
    required this.onSelect,
    this.keyPrefix = 'split-day',
    this.glossy = false,
  });

  /// Glassy filled pills, not outlined ones.
  final bool glossy;

  /// Each name's key is this, then its place.
  final String keyPrefix;

  final List<String> days;

  /// Null when what is shown is not one of [days].
  final int? selected;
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
    // A new screen size or text size moves the chosen name, so look again.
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

  /// Scrolls the chosen name into view.
  void _show() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final box = _chosen.currentContext?.findRenderObject();
      if (box == null) return;
      // Only this line scrolls, not the page around it, and the chosen name
      // stays out of the margins. The start of the name wins when it is wider
      // than the line.
      double at(double alignment) => RenderAbstractViewport.of(box)
          .getOffsetToReveal(
            box,
            alignment,
            rect: (Offset.zero & (box as RenderBox).size).inflate(Tokens.side),
          )
          .offset;

      position.jumpTo(
        math
            .min(math.max(position.pixels, at(1)), at(0))
            .clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    });
  }

  Widget _day(int i, String name) {
    final selected = i == widget.selected;
    final color = selected
        ? Tokens.bg
        : widget.glossy
        ? Tokens.text
        : Tokens.accent;
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
      decoration: widget.glossy
          ? null
          : BoxDecoration(
              color: selected ? Tokens.accent : null,
              borderRadius: BorderRadius.circular(Tokens.pill),
              border: Border.all(
                color: selected
                    ? Tokens.accent
                    : Tokens.accent.withValues(alpha: 0.4),
                width: 1.5,
              ),
            ),
      // A row, so a name stays in the middle of a taller pill.
      child: Row(
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
    Widget button(WidgetStatesController? states) => InkWell(
      key: selected ? _chosen : null,
      statesController: states,
      onTap: () => widget.onSelect(i),
      borderRadius: BorderRadius.circular(Tokens.pill),
      child: widget.glossy
          ? Sheen(
              color: selected ? Tokens.accent : Tokens.control,
              radius: Tokens.pill,
              child: pill,
            )
          : pill,
    );
    return Semantics(
      button: true,
      selected: selected,
      // The fill hides the ink, so a glassy pill shrinks while pressed.
      child: widget.glossy ? PressShrink(builder: button) : button(null),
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
