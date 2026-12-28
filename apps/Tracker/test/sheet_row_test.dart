import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/sheet_row.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  const sets = 'Last 102.5×12, 102.5×12, 102.5×12, 100×10, 100×10, 100×8, 90×8';

  onEveryPhone(
    'a long name, seven sets and a wide value',
    () => SheetRow(
      longName,
      sets,
      value: '102.5×12',
      valueCaption: 'set a baseline',
      onTap: () {},
    ),
    (t, size) {
      for (final s in [longName, sets, '102.5×12', 'set a baseline']) {
        expectInside(t, find.text(s), size);
      }
      expectTapTarget(t, find.byType(InkWell));
    },
  );

  onEveryPhone(
    'a long value',
    () => const SheetRow(longName, sets, value: '+102.5 kg, −12 reps'),
    (t, size) => expectInside(t, find.text('+102.5 kg, −12 reps'), size),
  );

  testWidgets('sizes, colours and the value at the end', (t) async {
    await pumpOn(
      t,
      const Column(
        children: [
          SheetRow(
            'Cable curl',
            'Last 25×9',
            value: '25×10',
            valueCaption: '+1 rep',
          ),
        ],
      ),
    );
    final title = t.widget<Text>(find.text('Cable curl')).style!;
    expect(title.fontSize, 17);
    expect(title.fontWeight, FontWeight.w700);
    final value = t.widget<Text>(find.text('25×10')).style!;
    expect(value.fontSize, 26);
    expect(value.color, Tokens.accent);
    expect(t.widget<Text>(find.text('Last 25×9')).style!.color, Tokens.muted);
    expect(t.getRect(find.text('25×10')).right, 390);
    expect(t.getSize(find.byType(SheetRow)).height, greaterThanOrEqualTo(62));
  });

  BorderSide topLine(WidgetTester t) {
    final box = t.widget<Container>(
      find.descendant(
        of: find.byType(SheetRow),
        matching: find.byType(Container),
      ),
    );
    return ((box.decoration! as BoxDecoration).border! as Border).top;
  }

  testWidgets('a line above, except on the first row', (t) async {
    await pumpOn(t, const Column(children: [SheetRow('A', 'b')]));
    expect(topLine(t).width, 1.5);
    expect(topLine(t).color, Tokens.line);
    await pumpOn(t, const Column(children: [SheetRow('A', 'b', first: true)]));
    expect(topLine(t), BorderSide.none);
  });

  testWidgets('a chevron and a tap only when tappable', (t) async {
    await pumpOn(t, const Column(children: [SheetRow('A', 'b')]));
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    var taps = 0;
    await pumpOn(
      t,
      Column(children: [SheetRow('A', 'b', onTap: () => taps++)]),
    );
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await t.tap(find.text('A'));
    expect(taps, 1);
  });
}
