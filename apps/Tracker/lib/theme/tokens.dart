import 'package:flutter/material.dart';

class Tokens {
  static const bg = Color(0xFF050706);
  static const text = Color(0xFFF4F7F5);
  static const muted = Color(0xFFA3B3AA);
  static const soft = Color(0xFFC9D6CE);
  static const green = Color(0xFF6BBF98);
  static const greenDeep = Color(0xFF2B6B4F);
  static const red = Color(0xFFA82A3B);
  static const redDeep = Color(0xFF85202F);
  static const coral = Color(0xFFD9606C);

  static const glassFill = Color(0x12FFFFFF);
  static const glassBorder = Color(0x1FFFFFFF);
  static const hairline = Color(0x14FFFFFF);
}

ThemeData buildTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: Tokens.bg,
    colorScheme: const ColorScheme.dark(
      primary: Tokens.green,
      onPrimary: Tokens.bg,
      // Without these, Flutter uses its own bright teal and pink.
      secondary: Tokens.green,
      onSecondary: Tokens.bg,
      secondaryContainer: Tokens.greenDeep,
      onSecondaryContainer: Tokens.text,
      error: Tokens.coral,
      onError: Tokens.bg,
      surface: Tokens.bg,
      onSurface: Tokens.text,
    ),
    textTheme: ThemeData.dark().textTheme.apply(
      bodyColor: Tokens.text,
      displayColor: Tokens.text,
    ),
    useMaterial3: true,
  );
}
