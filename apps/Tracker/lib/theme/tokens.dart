import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The colours of one theme. The hero cards have their own: [onHero] for text
/// on them and [heroAccent] for what is accented on them.
class Palette {
  const Palette({
    required this.id,
    required this.name,
    required this.bg,
    required this.top,
    required this.hero,
    required this.onHero,
    required this.heroAccent,
    required this.accent,
    required this.text,
    required this.soft,
    required this.muted,
    required this.control,
    required this.line,
    required this.coral,
    required this.down,
  });

  final String id;
  final String name;
  final Color bg;
  final Color top;
  final Color hero;
  final Color onHero;
  final Color heroAccent;
  final Color accent;
  final Color text;
  final Color soft;
  final Color muted;
  final Color control;
  final Color line;

  /// Delete and errors.
  final Color coral;

  /// Less than last time.
  final Color down;
}

/// A coloured tile: its fill, the text on it and the small text on it.
typedef TileColours = ({Color fill, Color text, Color small});

/// The first one is the default. Its app icon uses the same purple and lime.
const _palettes = [
  Palette(
    id: 'ultraviolet',
    name: 'Ultraviolet',
    bg: Color(0xFF100B1F),
    top: Color(0xFF181033),
    hero: Color(0xFF4A1FD1),
    onHero: Color(0xFFFFFFFF),
    heroAccent: Color(0xFFD9FF2E),
    accent: Color(0xFFD9FF2E),
    text: Color(0xFFFFFFFF),
    soft: Color(0xFFE6E1F5),
    muted: Color(0xFFC4BDD9),
    control: Color(0xFF221A38),
    line: Color(0xFF2E2546),
    coral: Color(0xFFFF7A8C),
    // Pink, so it never reads as the lime of "up".
    down: Color(0xFFFF8FB1),
  ),
  Palette(
    id: 'orange',
    name: 'Orange',
    bg: Color(0xFF141610),
    top: Color(0xFF141610),
    hero: Color(0xFFFF4B1F),
    onHero: Color(0xFF141610),
    heroAccent: Color(0xFF141610),
    accent: Color(0xFFFF4B1F),
    text: Color(0xFFFFFFFF),
    soft: Color(0xFFE4DFD9),
    muted: Color(0xFFB4B1AA),
    control: Color(0xFF262820),
    line: Color(0xFF2E3028),
    coral: Color(0xFFFF7A8C),
    down: Color(0xFF8CB8FF),
  ),
  Palette(
    id: 'yellow',
    name: 'Yellow',
    bg: Color(0xFF0E0E0E),
    top: Color(0xFF0E0E0E),
    hero: Color(0xFFFFC819),
    onHero: Color(0xFF111111),
    heroAccent: Color(0xFF111111),
    accent: Color(0xFFFFC819),
    text: Color(0xFFFFFFFF),
    soft: Color(0xFFE6E6E6),
    muted: Color(0xFFACACAC),
    control: Color(0xFF222222),
    line: Color(0xFF2C2C2C),
    coral: Color(0xFFFF7A8C),
    down: Color(0xFF8CB8FF),
  ),
  Palette(
    id: 'lime',
    name: 'Lime',
    bg: Color(0xFF0E0F0D),
    top: Color(0xFF0E0F0D),
    hero: Color(0xFF1C1E1A),
    onHero: Color(0xFFFFFFFF),
    heroAccent: Color(0xFFD6FF3F),
    accent: Color(0xFFD6FF3F),
    text: Color(0xFFFFFFFF),
    soft: Color(0xFFE2E4DC),
    muted: Color(0xFFADAFA6),
    control: Color(0xFF23251F),
    line: Color(0xFF2D3028),
    coral: Color(0xFFFF8A7A),
    down: Color(0xFFFF8A7A),
  ),
  Palette(
    id: 'tangerine',
    name: 'Tangerine',
    bg: Color(0xFF101B36),
    top: Color(0xFF101B36),
    hero: Color(0xFFFF6B35),
    onHero: Color(0xFF101B36),
    heroAccent: Color(0xFF101B36),
    accent: Color(0xFFFF6B35),
    text: Color(0xFFF5F7FF),
    soft: Color(0xFFDCE2F4),
    muted: Color(0xFFAAB6D6),
    control: Color(0xFF1C2A4D),
    line: Color(0xFF283861),
    coral: Color(0xFFFF7A8C),
    down: Color(0xFF7CC8FF),
  ),
  Palette(
    id: 'redgold',
    name: 'Red and gold',
    bg: Color(0xFF0E0B0B),
    top: Color(0xFF0E0B0B),
    hero: Color(0xFFC4101F),
    onHero: Color(0xFFFFFFFF),
    heroAccent: Color(0xFFFFD66B),
    accent: Color(0xFFFFD66B),
    text: Color(0xFFFFFFFF),
    soft: Color(0xFFE8DEDE),
    muted: Color(0xFFBCB0B0),
    control: Color(0xFF241B1B),
    line: Color(0xFF332626),
    coral: Color(0xFFFF7A8C),
    down: Color(0xFF8CC4FF),
  ),
];

/// The colours and sizes in use. The colours follow the chosen palette, so
/// they are read when a widget is built, never kept.
class Tokens {
  static const palettes = _palettes;

  static Palette _palette = _palettes.first;
  static Palette get palette => _palette;

  /// Takes the palette with this [id], or the default for one that is not
  /// there. True when it changed.
  static bool use(String? id) {
    final next = _palettes.firstWhere(
      (p) => p.id == id,
      orElse: () => _palettes.first,
    );
    if (next == _palette) return false;
    _palette = next;
    return true;
  }

  static Color get bg => _palette.bg;
  static Color get top => _palette.top;
  static Color get hero => _palette.hero;
  static Color get onHero => _palette.onHero;
  static Color get heroAccent => _palette.heroAccent;
  static Color get accent => _palette.accent;
  static Color get text => _palette.text;
  static Color get soft => _palette.soft;
  static Color get muted => _palette.muted;
  static Color get control => _palette.control;
  static Color get line => _palette.line;
  static Color get coral => _palette.coral;
  static Color get down => _palette.down;

  /// The hero cards are nearly black, so accent text on them glows and a light
  /// top turns them grey.
  static bool get darkCards => hero.computeLuminance() < 0.05;

  /// The fill of a selected pill: white, or the accent where the cards are
  /// dark.
  static Color get selected => darkCards ? accent : text;

  /// The fill of a helping muscle: the hero colour, or a faded accent where
  /// that would look the same as a main muscle.
  static Color get helping => hero == accent ? _faded : hero;

  static Color get _faded =>
      Color.alphaBlend(accent.withValues(alpha: 0.35), control);

  /// A dark shade of the theme's main colour, for what sits on a hero card.
  /// White can be read on it.
  static Color get deep {
    // The accents are lighter than the hero colours, so they need more black.
    final light = darkCards || hero == accent;
    return Color.lerp(
      darkCards ? accent : hero,
      Colors.black,
      light ? .7 : .4,
    )!;
  }

  /// The colours of the lift tiles, in order: the first is the large one. Where
  /// the cards already have the accent, the first two are pale shades of it.
  static List<TileColours> get tiles {
    final same = hero == accent;
    final main = darkCards ? accent : hero;
    TileColours dark(Color fill) => (fill: fill, text: bg, small: bg);
    return [
      dark(same ? Color.lerp(hero, Colors.white, 0.8)! : accent),
      dark(Color.lerp(main, Colors.white, same ? 0.4 : 0.6)!),
      (fill: deep, text: text, small: text),
      // Dark cards would blend into the page, so these two are lighter there.
      if (darkCards) ...[
        (
          fill: Color.lerp(control, Colors.white, 0.1)!,
          text: text,
          small: muted,
        ),
        (fill: _faded, text: text, small: text),
      ] else ...[
        (fill: control, text: text, small: muted),
        (fill: hero, text: onHero, small: onHero),
      ],
    ];
  }

  /// [colour] on a hero card, when it can be read there. Small text asks for a
  /// [min] of 4.5.
  static Color onCard(Color colour, {double min = 3}) =>
      contrast(colour, hero) >= min ? colour : onHero;

  /// The WCAG contrast ratio of two opaque colours, 1 to 21.
  static double contrast(Color a, Color b) {
    final x = a.computeLuminance();
    final y = b.computeLuminance();
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  static const side = 22.0;
  static const panelRadius = 34.0;

  /// Cards and tiles come closer to the screen's edge than text does.
  static const cardSide = 12.0;
  static const cardRadius = 28.0;

  /// The corners of buttons: a pill up to 58 high. A taller one, with a long
  /// label, keeps these corners so they never cut into the text.
  static const pill = 29.0;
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
    // A press dims softly, without a ripple.
    splashFactory: NoSplash.splashFactory,
    colorScheme: ColorScheme.dark(
      primary: Tokens.accent,
      onPrimary: Tokens.bg,
      // Without these, Flutter uses its own bright teal and pink.
      secondary: Tokens.accent,
      onSecondary: Tokens.bg,
      secondaryContainer: Tokens.hero,
      onSecondaryContainer: Tokens.onHero,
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
        shape: _rounded(Tokens.pill),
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
        side: BorderSide(color: Tokens.line, width: 1.5),
        textStyle: buttonText,
        shape: _rounded(Tokens.pill),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Tokens.control,
      shape: _rounded(24),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: Tokens.control,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Tokens.control,
      shape: _rounded(24),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Tokens.control,
      contentTextStyle: TextStyle(fontFamily: Tokens.font, color: Tokens.text),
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
      hintStyle: TextStyle(color: Tokens.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Tokens.accent, width: 1.5),
      ),
    ),
    useMaterial3: true,
  );
}
