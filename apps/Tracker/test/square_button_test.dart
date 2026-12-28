import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/round_back_button.dart';
import 'package:tracker/ui/widgets/square_button.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  onEveryPhone(
    'the two buttons',
    () => Row(
      children: [
        SquareButton(Icons.tune, 'Settings', () {}),
        const RoundBackButton(),
      ],
    ),
    (t, size) {
      for (final tip in ['Settings', 'Back']) {
        expectTapTarget(t, find.byTooltip(tip));
      }
    },
  );

  testWidgets('44 × 44, control colour, radius 16', (t) async {
    var taps = 0;
    await pumpOn(
      t,
      Center(child: SquareButton(Icons.tune, 'Settings', () => taps++)),
    );
    expect(t.getSize(find.byType(SquareButton)), const Size(44, 44));
    final style = t.widget<IconButton>(find.byType(IconButton)).style!;
    expect(style.backgroundColor!.resolve({}), Tokens.control);
    expect(
      style.shape!.resolve({}),
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
    await t.tap(find.byTooltip('Settings'));
    expect(taps, 1);
  });

  testWidgets('Back is a square button that goes back one screen', (t) async {
    await pumpOn(
      t,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(appBar: backAppBar('Settings')),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byType(SquareButton), findsOneWidget);
    expect(t.getSize(find.byType(SquareButton)), const Size(44, 44));
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(find.byType(RoundBackButton), findsNothing);
  });

  testWidgets('Back can be given its own action', (t) async {
    var taps = 0;
    await pumpOn(t, Center(child: RoundBackButton(onPressed: () => taps++)));
    await t.tap(find.byTooltip('Back'));
    expect(taps, 1);
  });
}
