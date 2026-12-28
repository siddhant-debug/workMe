import 'package:flutter/material.dart';

import '../../logic/plan_tabs.dart';
import 'plan_tabs_row.dart';

/// A sideways swipe anywhere on the page moves one tab: left to the next one,
/// right to the one before. It stops at both ends.
class SwipeTabs extends StatefulWidget {
  const SwipeTabs(
    this.tabs, {
    super.key,
    required this.selected,
    required this.onSelect,
    required this.child,
  });

  final List<PlanTab> tabs;

  /// A plan id, null for All.
  final int? selected;
  final ValueChanged<int?> onSelect;
  final Widget child;

  @override
  State<SwipeTabs> createState() => _SwipeTabsState();
}

class _SwipeTabsState extends State<SwipeTabs> {
  /// Shorter and slower than this is a wobble while scrolling, not a swipe.
  static const _far = 60.0;
  static const _fast = 300.0;

  double _moved = 0;

  void _end(DragEndDetails d) {
    final speed = d.primaryVelocity ?? 0;
    final move = speed.abs() >= _fast ? speed : _moved;
    if (speed.abs() < _fast && _moved.abs() < _far) return;
    final ids = <int?>[null, for (final t in widget.tabs) t.planId];
    final from = ids.indexOf(widget.selected);
    final to = from + (move < 0 ? 1 : -1);
    if (to >= 0 && to < ids.length) widget.onSelect(ids[to]);
  }

  @override
  Widget build(BuildContext context) {
    final on = PlanTabsRow.shows(widget.tabs);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: on ? (_) => _moved = 0 : null,
      onHorizontalDragUpdate: on ? (d) => _moved += d.primaryDelta ?? 0 : null,
      onHorizontalDragEnd: on ? _end : null,
      child: widget.child,
    );
  }
}
