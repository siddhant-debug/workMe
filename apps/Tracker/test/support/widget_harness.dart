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

/// The same check on every phone size and text scale. [child] sits in a
/// scrolling column with the side padding of a screen.
void onEveryPhone(
  String name,
  Widget Function() child,
  void Function(WidgetTester t, Size size) check,
) {
  for (final size in phones) {
    for (final text in textScales) {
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
