import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// The day names of a split on one line that scrolls sideways, with today
/// underlined and in view. It is drawn on a hero card.
class SplitLine extends StatefulWidget {
  const SplitLine(this.days, this.current, {super.key});

  /// Null is a rest day.
  final List<String?> days;
  final int current;

  @override
  State<SplitLine> createState() => _SplitLineState();
}

class _SplitLineState extends State<SplitLine> {
  final _scroll = ScrollController();
  final _today = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A new screen size or text size moves today, so look again.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _showToday();
  }

  @override
  void didUpdateWidget(SplitLine old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current || !listEquals(old.days, widget.days)) {
      _showToday();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showToday() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _today.currentContext?.findRenderObject();
      if (box == null || !_scroll.hasClients) return;
      // Only this line scrolls, not the page around it. Show the end of the
      // name, then its start, which wins when the name is wider than the line.
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        _scroll.position.ensureVisible(box, alignmentPolicy: policy);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final (i, day) in widget.days.indexed)
                Padding(
                  key: Key(
                    'split-day-$i${i == widget.current ? '-current' : ''}',
                  ),
                  // The gap stays outside the box that is scrolled into view.
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 18),
                  child: Container(
                    key: i == widget.current ? _today : null,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: i == widget.current
                              ? Tokens.heroAccent
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Text(
                      day ?? 'Rest',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Tokens.heroAccent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
