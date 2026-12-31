import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../theme/tokens.dart';

/// One side of a comparison in a coloured card: name or date, volume and a bar
/// for the volume.
class SessionBar extends StatelessWidget {
  const SessionBar({
    super.key,
    required this.title,
    required this.date,
    required this.unfinished,
    required this.kg,
    required this.share,
    required this.color,
  });

  final String title;

  /// Null when the title says it, as with a week.
  final String? date;

  /// Null when nothing is left open.
  final String? unfinished;
  final double kg;

  /// The length of the bar, 1 being the whole width.
  final double share;
  final Color color;

  /// The older side's bar, dimmer than the newer one's.
  static Color get olderColor =>
      Color.lerp(Tokens.hero, Tokens.onHero, 0.35)!;

  static TextStyle get _style => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: Tokens.onHero,
  );

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A long name or large text moves the volume below.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _style),
                if (date != null) Text(date!, style: _style),
                if (unfinished != null) Text(unfinished!, style: _style),
              ],
            ),
            Text('${fmtAmount(kg)} kg', style: _style),
          ],
        ),
        const SizedBox(height: 5),
        Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: share,
            child: Container(
              height: 14,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
