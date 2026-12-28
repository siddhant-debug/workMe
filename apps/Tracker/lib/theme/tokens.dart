import 'package:flutter/material.dart';

class Tokens {
  // Ultraviolet and lime, on dark. The app icon uses the same two.
  static const bg = Color(0xFF100B1F);
  static const top = Color(0xFF181033);
  static const hero = Color(0xFF4A1FD1);
  static const accent = Color(0xFFD9FF2E);
  static const text = Color(0xFFFFFFFF);
  static const soft = Color(0xFFE6E1F5);
  static const muted = Color(0xFFC4BDD9);
  static const control = Color(0xFF221A38);
  static const line = Color(0xFF2E2546);

  /// Delete and errors.
  static const coral = Color(0xFFFF7A8C);

  /// Less than last time. Pink, so it never reads as the lime of "up".
  static const down = Color(0xFFFF8FB1);

  static const side = 22.0;
  static const panelRadius = 34.0;
  static const font = 'BricolageGrotesque';
}

RoundedRectangleBorder _rounded(double radius) =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));

ThemeData buildTheme() {
  final buttonText = const TextStyle(
    fontFamily: Tokens.font,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: Tokens.font,
    scaffoldBackgroundColor: Tokens.bg,
    colorScheme: const ColorScheme.dark(
      primary: Tokens.accent,
      onPrimary: Tokens.bg,
      // Without these, Flutter uses its own bright teal and pink.
      secondary: Tokens.accent,
      onSecondary: Tokens.bg,
      secondaryContainer: Tokens.hero,
      onSecondaryContainer: Tokens.text,
      error: Tokens.coral,
      onError: Tokens.bg,
      surface: Tokens.bg,
      onSurface: Tokens.text,
    ),
    textTheme: ThemeData.dark().textTheme.apply(
      fontFamily: Tokens.font,
      bodyColor: Tokens.text,
      displayColor: Tokens.text,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Tokens.accent,
        foregroundColor: Tokens.bg,
        textStyle: buttonText,
        shape: _rounded(18),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Tokens.accent,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Tokens.text,
        side: const BorderSide(color: Tokens.line, width: 1.5),
        textStyle: buttonText,
        shape: _rounded(16),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Tokens.control,
      shape: _rounded(24),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Tokens.control,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Tokens.control,
      shape: _rounded(24),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Tokens.control,
      contentTextStyle: const TextStyle(
        fontFamily: Tokens.font,
        color: Tokens.text,
      ),
      actionTextColor: Tokens.accent,
      behavior: SnackBarBehavior.floating,
      shape: _rounded(16),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Tokens.bg : Tokens.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? Tokens.accent : Tokens.control,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Tokens.control,
      hintStyle: const TextStyle(color: Tokens.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Tokens.accent, width: 1.5),
      ),
    ),
    useMaterial3: true,
  );
}
