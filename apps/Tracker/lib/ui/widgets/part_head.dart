import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// The body part above its exercises in a list.
class PartHead extends StatelessWidget {
  PartHead(this.part) : super(key: Key('group-$part'));

  final String part;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 2),
    child: Text(
      part,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: Tokens.accent,
      ),
    ),
  );
}
