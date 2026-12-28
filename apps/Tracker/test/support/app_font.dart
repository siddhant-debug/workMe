import 'dart:io';

import 'package:flutter/services.dart';

/// The bundled font files, by weight.
const fontFiles = [
  'assets/fonts/BricolageGrotesque-Medium.ttf',
  'assets/fonts/BricolageGrotesque-SemiBold.ttf',
  'assets/fonts/BricolageGrotesque-Bold.ttf',
  'assets/fonts/BricolageGrotesque-ExtraBold.ttf',
];

/// Loads the real font, so layout tests measure real text widths. The default
/// test font is much wider.
Future<void> loadAppFont() async {
  final loader = FontLoader('BricolageGrotesque');
  for (final path in fontFiles) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}
