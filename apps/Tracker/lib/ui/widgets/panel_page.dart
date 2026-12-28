import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../theme/tokens.dart';

/// What is drawn on a hero-coloured card: text and icons take [Tokens.onHero]
/// unless told otherwise, and buttons are [Tokens.heroAccent]. A dialog opened
/// from in here must be given a context outside it.
class OnHero extends StatelessWidget {
  const OnHero({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filled = FilledButton.styleFrom(
      backgroundColor: Tokens.heroAccent,
      foregroundColor: Tokens.hero,
      disabledBackgroundColor: Tokens.onHero.withValues(alpha: 0.12),
      disabledForegroundColor: Tokens.onHero.withValues(alpha: 0.38),
    );
    final text = TextButton.styleFrom(foregroundColor: Tokens.heroAccent);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: filled.merge(theme.filledButtonTheme.style),
        ),
        textButtonTheme: TextButtonThemeData(
          style: text.merge(theme.textButtonTheme.style),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: Tokens.onHero),
        child: IconTheme.merge(
          data: IconThemeData(color: Tokens.onHero),
          child: child,
        ),
      ),
    );
  }
}

/// A soft highlight along a card's rounded top edge.
class Gloss extends StatelessWidget {
  const Gloss({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: 90,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: PanelPage._round,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Tokens.onHero.withValues(alpha: 0.13),
                Tokens.onHero.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
      child,
    ],
  );
}

/// A card across the whole sheet, like the hero: rounded on top, with the
/// sheet's rounded edge over its bottom. Hero-coloured unless [color] is
/// given.
class FullBleed extends StatelessWidget {
  const FullBleed({super.key, required this.child, this.color});

  final Widget child;

  /// A quieter card for long content, which keeps the text's usual colours.
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 18),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? Tokens.hero,
        borderRadius: PanelPage._round,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (color == null)
            _body(OnHero(child: child))
          else
            Gloss(child: _body(child)),
          SizedBox(
            height: Tokens.panelRadius,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Tokens.bg,
                borderRadius: PanelPage._round,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _body(Widget content) => Padding(
    padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 20),
    child: content,
  );
}

/// Top panel, hero panel and sheet in one list.
/// [sheet] is a list, not one column, so a long history stays lazy.
class PanelPage extends StatelessWidget {
  const PanelPage({
    super.key,
    required this.top,
    required this.sheet,
    this.hero,
    this.padStatusBar = true,
    this.bottomInset = 120,
    this.cache,
    this.gloss = false,
  });

  /// A soft highlight on the hero card.
  final bool gloss;

  final Widget top;
  final Widget? hero;
  final List<Widget> sheet;

  /// False when a fixed header above already covers the status bar.
  final bool padStatusBar;

  /// 120 clears the floating tab bar. Use 40 on pushed screens.
  final double bottomInset;

  /// How far past the screen's edges to build. Null is Flutter's own 250.
  final double? cache;

  static const _round = BorderRadius.vertical(
    top: Radius.circular(Tokens.panelRadius),
  );

  Widget _heroBody() => Padding(
    padding: const EdgeInsets.fromLTRB(Tokens.side, 22, Tokens.side, 20),
    child: OnHero(child: hero!),
  );

  @override
  Widget build(BuildContext context) {
    final safeTop =padStatusBar ? MediaQuery.paddingOf(context).top : 0.0;
    final pull = MediaQuery.sizeOf(context).height;
    final cap = SizedBox(
      height: Tokens.panelRadius,
      width: double.infinity,
      child: DecoratedBox(
        decoration: BoxDecoration(color: Tokens.bg, borderRadius: _round),
      ),
    );
    final panels = ColoredBox(
      color: Tokens.top,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              Tokens.side,
              safeTop + 12,
              Tokens.side,
              18,
            ),
            child: top,
          ),
          if (hero == null)
            cap
          else
            DecoratedBox(
              decoration: BoxDecoration(
                color: Tokens.hero,
                borderRadius: _round,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (gloss)
                    Gloss(child: _heroBody())
                  else
                    _heroBody(),
                  cap,
                ],
              ),
            ),
        ],
      ),
    );
    final list = ListView(
      scrollCacheExtent: cache == null
          ? null
          : ScrollCacheExtent.pixels(cache!),
      padding: EdgeInsets.only(bottom: bottomInset),
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            // Fills the space that shows when the list is pulled down.
            Positioned(
              left: 0,
              right: 0,
              top: -pull,
              height: pull,
              child: ColoredBox(color: Tokens.top),
            ),
            panels,
          ],
        ),
        for (final w in sheet)
          if (w is FullBleed)
            w
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
              child: w,
            ),
      ],
    );
    return Stack(
      children: [
        // The fill above the list must not paint over a fixed header.
        ClipRect(child: list),
        // Keeps scrolled text from sliding under the clock.
        if (safeTop > 0)
          Positioned(
            key: const Key('status-strip'),
            left: 0,
            right: 0,
            top: 0,
            height: safeTop,
            child: ColoredBox(color: Tokens.top),
          ),
      ],
    );
  }
}
