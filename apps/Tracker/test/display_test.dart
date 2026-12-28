import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/display.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  onEveryPhone(
    'long hero text',
    () => const Display(longName, 148),
    (t, size) {
      expectInside(t, find.byType(FittedBox), size);
      // One line, shrunk to fit: far lower than two lines of 148.
      expect(t.getSize(find.byType(Display)).height, lessThan(148));
      expect(t.widget<Text>(find.text(longName)).maxLines, 1);
    },
  );

  testWidgets('style, colour and key', (t) async {
    await pumpOn(
      t,
      const Display('Rest', 100, color: Tokens.accent, textKey: Key('title')),
    );
    final text = t.widget<Text>(find.byKey(const Key('title')));
    expect(text.data, 'Rest');
    expect(text.style!.fontSize, 100);
    expect(text.style!.fontWeight, FontWeight.w800);
    expect(text.style!.letterSpacing, moreOrLessEquals(-3.5));
    expect(text.style!.height, 1.05);
    expect(text.style!.color, Tokens.accent);
  });

  testWidgets('text scaling stops at 1.3', (t) async {
    Future<double> heightAt(double scale) async {
      await pumpOn(t, const Center(child: Display('8', 60)), text: scale);
      return t.getSize(find.byType(Display)).height;
    }

    final normal = await heightAt(1.0);
    expect(await heightAt(2.0), moreOrLessEquals(normal * 1.3, epsilon: 2));
  });
}
