import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/ui/widgets/section_head.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  onEveryPhone(
    'a long heading with a trailing label',
    () => const SectionHead(longName, trailing: Text('kg × reps')),
    (t, size) {
      expectInside(t, find.text(longName), size);
      expectInside(t, find.text('kg × reps'), size);
    },
  );

  testWidgets('25 px heavy, the trailing widget at the end', (t) async {
    await pumpOn(
      t,
      const SectionHead('Beat last time', trailing: Text('kg × reps')),
    );
    final style = t.widget<Text>(find.text('Beat last time')).style!;
    expect(style.fontSize, 25);
    expect(style.fontWeight, FontWeight.w800);
    expect(t.getRect(find.text('kg × reps')).right, 390);
  });
}
