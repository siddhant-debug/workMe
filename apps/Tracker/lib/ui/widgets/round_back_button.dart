import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// The back button of every screen.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onPressed});

  /// Null goes back one screen.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Back',
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      style: IconButton.styleFrom(
        backgroundColor: Tokens.glassFill,
        foregroundColor: Tokens.soft,
        side: const BorderSide(color: Tokens.glassBorder),
      ),
      icon: const Icon(Icons.chevron_left),
    );
  }
}

/// The top bar of the form screens, with the same back button.
AppBar backAppBar(String title) => AppBar(
  backgroundColor: Colors.transparent,
  leadingWidth: 68,
  leading: const Center(child: RoundBackButton()),
  titleSpacing: 0,
  title: Text(title),
);
