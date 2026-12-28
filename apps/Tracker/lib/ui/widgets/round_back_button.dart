import 'package:flutter/material.dart';

import 'square_button.dart';

/// The back button of every screen.
class RoundBackButton extends StatelessWidget {
  const RoundBackButton({super.key, this.onPressed});

  /// Null goes back one screen.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SquareButton(
      Icons.chevron_left,
      'Back',
      onPressed ?? () => Navigator.of(context).maybePop(),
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
