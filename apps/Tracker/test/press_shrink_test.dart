import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/ui/widgets/press_shrink.dart';

void main() {
  Future<void> pumpButton(WidgetTester t, {bool still = false}) {
    return t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: still),
            child: Center(
              child: PressShrink(
                builder: (states) => FilledButton(
                  onPressed: () {},
                  statesController: states,
                  child: const Text('Go'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double scale(WidgetTester t) => t
      .widget<ScaleTransition>(
        find.descendant(
          of: find.byType(AnimatedScale),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  testWidgets('a quick tap still shows the whole shrink', (t) async {
    await pumpButton(t);
    // Down and up with no frame between, as a light tap can be.
    await t.tap(find.text('Go'));
    await t.pump();
    var smallest = 1.0;
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 10));
      if (scale(t) < smallest) smallest = scale(t);
    }
    expect(smallest, closeTo(0.96, 0.001));
    await t.pumpAndSettle();
    expect(scale(t), 1);
  });

  testWidgets('a held button stays small until it is let go', (t) async {
    await pumpButton(t);
    final press = await t.startGesture(t.getCenter(find.text('Go')));
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    expect(scale(t), closeTo(0.96, 0.001));
    await press.up();
    await t.pumpAndSettle();
    expect(scale(t), 1);
  });

  testWidgets('with animations off it does not stay small', (t) async {
    await pumpButton(t, still: true);
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(scale(t), 1);
  });
}
