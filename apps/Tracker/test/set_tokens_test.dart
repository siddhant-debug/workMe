import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/suggestion.dart';
import 'package:tracker/ui/widgets/set_tokens.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  const seven = [
    SetLog(102.5, 12),
    SetLog(102.5, 11),
    SetLog(102.5, 10),
    SetLog(100, 12),
    SetLog(100, 10),
    SetLog(100, 8),
    SetLog(90, 12),
  ];

  onEveryPhone(
    'seven heavy sets',
    () => const SetTokens(seven),
    (t, size) {
      expectInside(t, find.byType(Text), size);
      // No token broke in two: all are as high as the shortest one.
      final heights = {
        for (final s in ['102.5×12', '102.5×11', '90×12'])
          t.getSize(find.text(s)).height,
      };
      expect(heights, hasLength(1));
    },
  );

  testWidgets('one unbreakable text per set', (t) async {
    await pumpOn(t, const SetTokens([SetLog(25, 12), SetLog(25, 12)]));
    expect(find.text('25×12'), findsNWidgets(2));
    expect(t.widget<Text>(find.text('25×12').first).softWrap, isFalse);
  });

  testWidgets('bodyweight sets', (t) async {
    await pumpOn(
      t,
      const SetTokens([SetLog(0, 8), SetLog(10, 6)], bodyweight: true),
    );
    expect(find.text('BW×8'), findsOneWidget);
    expect(find.text('+10×6'), findsOneWidget);
  });
}
