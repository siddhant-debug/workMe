import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

class TabItem {
  const TabItem(this.label, this.icon);
  final String label;
  final IconData icon;
}

const _barRadius = 22.0;

BoxDecoration get _barBox => BoxDecoration(
  color: Tokens.control,
  borderRadius: BorderRadius.circular(_barRadius),
  border: Border.all(color: Tokens.line, width: 1.5),
);

class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });

  final List<TabItem> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 66,
      padding: const EdgeInsets.all(4),
      decoration: _barBox,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == index,
                label: items[i].label,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(i),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        items[i].icon,
                        size: 24,
                        color: i == index ? Tokens.accent : Tokens.muted,
                      ),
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
                          color: i == index ? Tokens.accent : Tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the tab bar turns into while a list is scrolled: one round button with
/// the icon of the current tab. Tapping it brings the full bar back.
class CollapsedTabButton extends StatelessWidget {
  const CollapsedTabButton({super.key, required this.item, required this.onTap});

  final TabItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Show tabs, now on ${item.label}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 66,
          height: 66,
          alignment: Alignment.center,
          decoration: _barBox,
          child: Icon(item.icon, size: 26, color: Tokens.accent),
        ),
      ),
    );
  }
}
