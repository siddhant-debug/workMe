import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'glass.dart';

class TabItem {
  const TabItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// The pill behind the selected tab, over the glass.
const _pill = 0.12;

/// The accent, unless it cannot be read when a hero card is behind the bar.
Color get selectedTabColor {
  final glass = Color.alphaBlend(
    Tokens.control.withValues(alpha: Glass.tint),
    Tokens.hero,
  );
  final behind = Color.alphaBlend(Tokens.text.withValues(alpha: _pill), glass);
  return Tokens.contrast(Tokens.accent, behind) >= 4.5
      ? Tokens.accent
      : Tokens.text;
}

class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    this.shown = true,
    this.fadeKey,
  });

  final List<TabItem> items;
  final int index;
  final ValueChanged<int> onTap;
  final bool shown;
  final Key? fadeKey;

  @override
  Widget build(BuildContext context) {
    return Glass(
      shown: shown,
      fadeKey: fadeKey,
      child: SizedBox(
        height: 66,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedAlign(
                alignment: Alignment(-1 + 2 * index / (items.length - 1), 0),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / items.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    key: const Key('tab-pill'),
                    decoration: BoxDecoration(
                      color: Tokens.text.withValues(alpha: _pill),
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(child: _tab(context, i)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, int i) {
    final color = i == index ? selectedTabColor : Tokens.soft;
    return Semantics(
      button: true,
      selected: i == index,
      label: items[i].label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTap(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(items[i].icon, size: 24, color: color),
            const SizedBox(height: 3),
            Text(
              items[i].label,
              maxLines: 1,
              softWrap: false,
              // The bar has a fixed height.
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.4),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What the tab bar turns into while a list is scrolled: one round button with
/// the icon of the current tab. Tapping it brings the full bar back.
class CollapsedTabButton extends StatelessWidget {
  const CollapsedTabButton({
    super.key,
    required this.item,
    required this.onTap,
    this.shown = true,
    this.fadeKey,
  });

  final TabItem item;
  final VoidCallback onTap;
  final bool shown;
  final Key? fadeKey;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Show tabs, now on ${item.label}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Glass(
          shown: shown,
          fadeKey: fadeKey,
          child: SizedBox.square(
            dimension: 66,
            child: Icon(item.icon, size: 26, color: selectedTabColor),
          ),
        ),
      ),
    );
  }
}
