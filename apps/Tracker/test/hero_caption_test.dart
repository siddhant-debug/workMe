import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/hero_caption.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  onEveryPhone(
    'two long sides',
    () => const HeroCaption(longName, longName),
    (t, size) => expectInside(t, find.text(longName), size),
  );

  testWidgets('the sides sit at the two ends, 15 px bold lime', (t) async {
    await pumpOn(t, const HeroCaption('Day 2 of 7', '8 exercises'));
    expect(t.getRect(find.text('Day 2 of 7')).left, 0);
    expect(t.getRect(find.text('8 exercises')).right, 390);
    final style = t.widget<Text>(find.text('Day 2 of 7')).style!;
    expect(style.fontSize, 15);
    expect(style.fontWeight, FontWeight.w700);
    expect(style.color, Tokens.accent);
  });

  testWidgets('an empty left side keeps the right one at the end', (t) async {
    await pumpOn(t, const HeroCaption('', '8 exercises'));
    expect(t.getRect(find.text('8 exercises')).right, 390);
  });

  testWidgets('with nothing on the right the left side takes the line', (
    t,
  ) async {
    const long = 'Upper body push day, past 3 months';
    await pumpOn(t, const HeroCaption('x', ''));
    final oneLine = t.getSize(find.text('x')).height;
    await pumpOn(t, const HeroCaption(long, ''));
    expect(t.getSize(find.text(long)).height, oneLine);
    // Wider than the half it had before.
    expect(t.getSize(find.text(long)).width, greaterThan(195));
  });

  onEveryPhone(
    'a long left side alone',
    () => const HeroCaption(longName, ''),
    (t, size) => expectInside(t, find.text(longName), size),
  );
}
