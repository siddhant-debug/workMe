import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/tokens.dart';

/// The loading screen: blocks drop in and the +1 lands on top, in the colours
/// of the theme.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    _time.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  /// [child], falling into place from [start] on (a share of the falling
  /// time, which is the first 60%: the finished stack then stays a moment).
  Widget _drop(double start, Widget child) {
    final fall = CurvedAnimation(
      parent: _time,
      curve: Interval(
        start * 0.6,
        (start + 0.35) * 0.6,
        curve: Curves.easeOutBack,
      ),
    );
    return AnimatedBuilder(
      animation: fall,
      child: child,
      builder: (_, child) => Opacity(
        opacity: fall.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, -90 * (1 - fall.value)),
          child: child,
        ),
      ),
    );
  }

  /// A block of the stack, [shift] to the right of the middle.
  Widget _block(double start, double shift, double opacity) => _drop(
    start,
    Padding(
      padding: EdgeInsets.only(
        top: 8,
        left: shift > 0 ? shift : 0,
        right: shift < 0 ? -shift : 0,
      ),
      child: SizedBox(
        width: 176,
        height: 44,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Tokens.onHero.withValues(alpha: opacity),
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tagline = Tokens.contrast(Tokens.heroAccent, Tokens.hero) >= 4.5
        ? Tokens.heroAccent
        : Tokens.onHero;
    final screen = Material(
      color: Tokens.hero,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 32, 28, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      _drop(
                        0.5,
                        Padding(
                          padding: const EdgeInsets.only(left: 56),
                          child: Container(
                            width: 148,
                            height: 72,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: Tokens.heroAccent,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '+1',
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                color: Tokens.hero,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _block(0.36, -40, 1),
                      _block(0.24, 36, 0.72),
                      _block(0.12, -36, 0.48),
                      _block(0, 24, 0.28),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'PlusOne',
                  style: TextStyle(
                    fontSize: 72,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -2,
                    color: Tokens.onHero,
                  ),
                ),
              ),
              Text(
                'One more rep than last time.',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: tagline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Dark clock and battery on a light background. The app's own light ones
    // come back when this screen goes.
    final light =
        ThemeData.estimateBrightnessForColor(Tokens.hero) == Brightness.light;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: screen,
    );
  }
}
