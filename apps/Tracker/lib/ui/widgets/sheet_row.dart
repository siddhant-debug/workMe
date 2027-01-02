import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// A row of the sheet: name and caption on the left, value on the right.
class SheetRow extends StatelessWidget {
  const SheetRow(
    this.title,
    this.caption, {
    super.key,
    this.value,
    this.valueCaption,
    this.valueCaptionColor,
    this.captionWidget,
    this.onTap,
    this.first = false,
    this.tapIcon = Icons.chevron_right,
    this.valueSize = 26,
    this.valueColor,
  });

  final double valueSize;

  /// Null is the accent.
  final Color? valueColor;

  final String title;
  final String caption;
  final String? value;
  final String? valueCaption;

  /// Null is muted. A gain or a loss has its own colour.
  final Color? valueCaptionColor;

  /// Shown in place of [caption], for more than plain text.
  final Widget? captionWidget;
  final VoidCallback? onTap;

  /// The first row has no line above it.
  final bool first;

  /// Shown at the end of a tappable row.
  final IconData tapIcon;

  static TextStyle get _caption => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Tokens.muted,
  );

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  captionWidget ?? Text(caption, style: _caption),
                ],
              ),
            ),
            if (value != null || valueCaption != null) ...[
              const SizedBox(width: 12),
              // The name keeps more than half of the row.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * 0.42,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (value != null)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value!,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: valueSize,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.035 * valueSize,
                            color: valueColor ?? Tokens.accent,
                          ),
                        ),
                      ),
                    if (valueCaption != null)
                      Text(
                        valueCaption!,
                        textAlign: TextAlign.end,
                        style: _caption.copyWith(color: valueCaptionColor),
                      ),
                  ],
                ),
              ),
            ],
            if (onTap != null)
              Icon(tapIcon, color: Tokens.muted),
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, child: row);
  }
}
