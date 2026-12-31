import 'dart:math' as math;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import '../../theme/tokens.dart';
import 'panel_page.dart';
import 'press_shrink.dart';
import 'sheen.dart';

/// The days to choose from, on one line that slides sideways. The chosen one
/// is filled and kept in view. The line opens with [lead] at the left.
class DayPicker extends StatefulWidget implements SpansPage {
  const DayPicker(
    this.days, {
    super.key,
    required this.selected,
    required this.onSelect,
    this.lead,
    this.done = const {},
    this.keyPrefix = 'split-day',
    this.onHero = false,
    this.glossy = false,
  });

  /// Glassy filled pills, not outlined ones.
  final bool glossy;

  /// Drawn on a hero-coloured card.
  final bool onHero;

  /// Each name's key is this, then its place.
  final String keyPrefix;

  /// Null is a rest day, which cannot be picked.
  final List<String?> days;

  /// Null when what is shown is not one of [days].
  final int? selected;

  /// The day put at the left margin, when the line opens and when it changes.
  final int? lead;

  /// The days trained this week, which get a tick.
  final Set<int> done;
  final ValueChanged<int> onSelect;

  @override
  State<DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<DayPicker> {
  final _scroll = ScrollController();
  final _chosen = GlobalKey();
  final _lead = GlobalKey();

  // For a lead on a line that slides: the gap before it is as wide as the
  // margin, so the day before is off the screen, and the line gets enough
  // room at its end for the lead to reach the left.
  static const _gap = 8.0;
  bool _apart = false;
  double _tail = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A new screen size or text size moves the chosen day, so look again.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    // Once another day is picked, that one stays in view, not the lead.
    _show(lead: widget.selected == widget.lead);
  }

  @override
  void didUpdateWidget(DayPicker old) {
    super.didUpdateWidget(old);
    if (old.lead != widget.lead) {
      _show(lead: true);
    } else if (old.selected != widget.selected) {
      _show();
    } else if (!setEquals(old.done, widget.done)) {
      // A tick widens its chip, so those after it move.
      _show(lead: widget.selected == widget.lead);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls the chosen day into view, or the lead one to the left.
  void _show({bool lead = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      // Only this line scrolls, not the page around it, and the chosen day
      // stays out of the margins. The start of the name wins when it is wider
      // than the line.
      double at(RenderObject box, double alignment) =>
          RenderAbstractViewport.of(box)
              .getOffsetToReveal(
                box,
                alignment,
                rect: (Offset.zero & (box as RenderBox).size).inflate(
                  Tokens.side,
                ),
              )
              .offset;

      final start = _lead.currentContext?.findRenderObject();
      if (start != null) {
        // How far the line would slide with neither the wide gap nor the room.
        final end =
            position.maxScrollExtent -
            _tail -
            (_apart ? Tokens.side - _gap : 0);
        final apart = widget.lead! > 0 && end > 0.5;
        final tail = end > 0.5
            ? math.max(0.0, at(start, 0) - (position.maxScrollExtent - _tail))
            : 0.0;
        if (apart != _apart || (tail - _tail).abs() > 0.5) {
          setState(() {
            _apart = apart;
            _tail = tail;
          });
          _show(lead: lead);
          return;
        }
      }

      final first = lead ? start : null;
      final box = first ?? _chosen.currentContext?.findRenderObject();
      if (box == null) return;
      position.jumpTo(
        (first != null
                ? at(box, 0)
                : math.min(math.max(position.pixels, at(box, 1)), at(box, 0)))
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
        : widget.glossy
        ? Tokens.text
        : accent;
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 8),
      decoration: widget.glossy
          ? null
          : BoxDecoration(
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
          if (widget.done.contains(i)) ...[
            Icon(
              Icons.check,
              size: 18,
              color: color,
              semanticLabel: 'Done this week',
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
    );
    Widget button(WidgetStatesController? states) => InkWell(
      key: selected ? _chosen : null,
      statesController: states,
      onTap: name == null ? null : () => widget.onSelect(i),
      borderRadius: BorderRadius.circular(Tokens.pill),
      child: widget.glossy
          ? Sheen(
              color: selected ? accent : Tokens.control,
              radius: Tokens.pill,
              child: pill,
            )
          : pill,
    );
    return Semantics(
      button: name != null,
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
    padding: EdgeInsets.only(left: Tokens.side, right: Tokens.side + _tail),
    child: Row(
      children: [
        for (final (i, name) in widget.days.indexed)
          Padding(
            key: Key(
              '${widget.keyPrefix}-$i'
              '${i == widget.selected ? '-current' : ''}',
            ),
            // The gap stays outside the box that is scrolled into view.
            padding: EdgeInsets.only(
              left: i == 0
                  ? 0
                  : i == widget.lead && _apart
                  ? Tokens.side
                  : _gap,
            ),
            child: KeyedSubtree(
              key: i == widget.lead ? _lead : null,
              child: _day(i, name),
            ),
          ),
      ],
    ),
  );
}
