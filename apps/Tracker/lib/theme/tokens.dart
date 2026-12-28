import 'package:flutter/material.dart';

class Tokens {
  static const bg = Color(0xFF0B1310);
  static const top = Color(0xFF0F2A20);
  static const hero = Color(0xFF1D5C43);
  static const accent = Color(0xFFD6FF3F);
  static const text = Color(0xFFF3F7F4);
  static const soft = Color(0xFFD5E0DA);
  static const muted = Color(0xFF9FB3A9);
  static const control = Color(0xFF1B2A23);
  static const line = Color(0xFF22302A);
  static const coral = Color(0xFFFF8A7A);

  static const side = 22.0;
  static const panelRadius = 34.0;
  static const font = 'BricolageGrotesque';

  // Old names, used by screens not yet redesigned. Removed in the last step.
  static const green = accent;
  static const greenDeep = hero;
  static const glassFill = control;
  static const glassBorder = line;
  static const hairline = line;
  // Keep the old red until its last button is redesigned: those buttons have
  // white text, which cannot be read on lime.
  static const red = Color(0xFFA82A3B);
  static const redDeep = Color(0xFF85202F);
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
