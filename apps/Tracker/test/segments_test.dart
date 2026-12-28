import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/segments.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  Widget segments(
    List<String> values,
    String selected, [
    ValueChanged<String>? onSelect,
  ]) => Segments<String>(
    values: values,
    selected: selected,
    label: (v) => v,
    keyOf: (v) => Key('seg-$v'),
    onSelect: onSelect ?? (_) {},
  );

  const ranges = ['1W', '1M', '3M', '6M', 'All'];

  onEveryPhone(
    'five ranges',
    () => segments(ranges, '3M'),
    (t, size) {
      for (final v in ranges) {
        expectTapTarget(t, find.byKey(Key('seg-$v')));
        expectInside(t, find.text(v), size);
      }
      final widths = {
        for (final v in ranges)
          t.getSize(find.byKey(Key('seg-$v'))).width.roundToDouble(),
      };
      expect(widths, hasLength(1));
    },
  );

  onEveryPhone(
    'long labels',
    () => segments(const [longName, 'Push'], 'Push'),
    (t, size) => expectInside(t, find.text(longName), size),
  );

  testWidgets('the selected one is light with a dark label', (t) async {
    String? picked;
    await pumpOn(
      t,
      Column(children: [segments(ranges, '3M', (v) => picked = v)]),
    );
    BoxDecoration box(String v) =>
        t
                .widget<Container>(
                  find.descendant(
                    of: find.byKey(Key('seg-$v')),
                    matching: find.byType(Container),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(box('3M').color, Tokens.text);
    expect(box('1W').color, Tokens.control);
    expect(box('1W').borderRadius, BorderRadius.circular(Tokens.pill));
    expect(t.widget<Text>(find.text('3M')).style!.color, Tokens.bg);
    expect(t.widget<Text>(find.text('1W')).style!.color, Tokens.muted);
    expect(t.getSize(find.byKey(const Key('seg-1W'))).height, 44);
    await t.tap(find.text('6M'));
    expect(picked, '6M');
  });
}
