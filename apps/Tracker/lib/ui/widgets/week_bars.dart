import 'package:flutter/material.dart';

import '../../logic/format.dart';
import '../../logic/session_change.dart';
import '../../theme/tokens.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The kg of each day as a pair of bars, this week's beside last week's, on a
/// hero-coloured card.
class WeekBars extends StatelessWidget {
  const WeekBars(this.days, {super.key, required this.hasLast});

  final List<DayKg> days;

  /// False leaves out last week's bars and the legend.
  final bool hasLast;

  static const _height = 96.0;

  static Color get _lastColor => Color.lerp(Tokens.hero, Tokens.onHero, 0.35)!;

  @override
  Widget build(BuildContext context) {
    final most = days.fold(
      0.0,
      (m, d) => [m, d.kg, d.lastKg].reduce((a, b) => a > b ? a : b),
    );
    Widget bar(double kg, Color color) => Expanded(
      child: Container(
        height: most <= 0 ? 0 : _height * kg / most,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: Tokens.onHero,
    );
    Widget legend(Color color, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 7),
        Flexible(child: Text(text, style: style)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: [
            for (final d in days)
              '${_days[d.weekday - 1]} ${fmtThousands(d.kg)} kg'
                  '${hasLast ? ', last week ${fmtThousands(d.lastKg)} kg' : ''}',
          ].join('. '),
          child: ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final d in days)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        children: [
                          SizedBox(
                            height: _height,
                            // One day alone does not fill the whole card.
                            width: 56,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (hasLast) bar(d.lastKg, _lastColor),
                                bar(d.kg, Tokens.onHero),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(_days[d.weekday - 1], style: style),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (hasLast) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 4,
            children: [
              legend(Tokens.onHero, 'This week'),
              legend(_lastColor, 'Last week'),
            ],
          ),
        ],
      ],
    );
  }
}
