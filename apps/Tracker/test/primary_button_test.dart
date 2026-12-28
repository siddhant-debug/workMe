import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/ui/widgets/primary_button.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  onEveryPhone(
    'a long label with an icon',
    () => PrimaryButton(longName, () {}, icon: Icons.play_arrow),
    (t, size) {
      expectInside(t, find.text(longName), size);
      expectTapTarget(t, find.byType(FilledButton));
    },
  );

  testWidgets('one FilledButton, 58 high and full width', (t) async {
    var taps = 0;
    await pumpOn(
      t,
      Column(children: [PrimaryButton('Start workout', () => taps++)]),
    );
    expect(find.byType(FilledButton), findsOneWidget);
    expect(t.getSize(find.byType(FilledButton)), const Size(390, 58));
    await t.tap(find.text('Start workout'));
    expect(taps, 1);
  });

  testWidgets('no callback means disabled', (t) async {
    await pumpOn(t, const PrimaryButton('Done', null));
    expect(t.widget<FilledButton>(find.byType(FilledButton)).enabled, isFalse);
  });
}
