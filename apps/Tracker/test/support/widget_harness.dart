import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';

const phones = [
  Size(320, 568),
  Size(375, 667),
  Size(390, 844),
  Size(440, 956),
];
const textScales = [1.0, 1.4];

/// What a layout has to survive: the smallest phone with large text, and the
/// user's phone and the largest phone with normal text.
const layouts = [
  (Size(320, 568), 1.4),
  (Size(390, 844), 1.0),
  (Size(440, 956), 1.0),
];

/// The text scales [layouts] has for [phone]; none for a phone not in it.
List<double> textScalesOn(Size phone) => [
  for (final (size, text) in layouts)
    if (size == phone) text,
];

/// Forty letters.
const longName = 'Incline dumbbell press with a long pause';

Future<void> pumpOn(
  WidgetTester t,
  Widget child, {
  Size size = const Size(390, 844),
  double text = 1.0,
  EdgeInsets padding = EdgeInsets.zero,
  TargetPlatform? platform,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme().copyWith(platform: platform),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(text),
          padding: padding,
        ),
        child: app!,
      ),
      home: Scaffold(body: child),
    ),
  );
  await t.pumpAndSettle();
}

/// The same check on each of [layouts]. [child] sits in a scrolling column with
/// the side padding of a screen.
void onEveryPhone(
  String name,
  Widget Function() child,
  void Function(WidgetTester t, Size size) check,
) {
  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('$name fits ${size.width.toInt()}×${size.height.toInt()} '
          'at $text', (t) async {
        await pumpOn(
          t,
          SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: Tokens.side),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [child()],
            ),
          ),
          size: size,
          text: text,
        );
        expect(t.takeException(), isNull);
        check(t, size);
      });
    }
  }
}

/// [finder] is inside the screen from side to side.
void expectInside(WidgetTester t, Finder finder, Size size) {
  for (final e in finder.evaluate()) {
    final rect = t.getRect(find.byWidget(e.widget));
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(size.width + 0.5));
  }
}

void expectTapTarget(WidgetTester t, Finder finder) {
  final size = t.getSize(finder);
  expect(size.width, greaterThanOrEqualTo(44));
  expect(size.height, greaterThanOrEqualTo(44));
}
