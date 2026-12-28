import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/floating_tab_bar.dart';
import 'package:tracker/ui/widgets/glass.dart';
import 'package:tracker/ui/widgets/panel_page.dart';
import 'package:tracker/ui/widgets/square_button.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

const _items = [
  TabItem('Today', Icons.home_outlined),
  TabItem('Workout', Icons.fitness_center),
  TabItem('Progress', Icons.show_chart),
  TabItem('History', Icons.history),
];

void main() {
  setUpAll(loadAppFont);
  tearDown(() => Tokens.use('ultraviolet'));

  for (final p in Tokens.palettes) {
    test('the bar can be read in ${p.id}, whatever is behind it', () {
      Tokens.use(p.id);
      const white = Color(0xFFFFFFFF);
      for (final (behind, ratio) in [
        (Tokens.bg, 4.5),
        (Tokens.top, 4.5),
        (Tokens.hero, 4.5),
        (white, 3.0),
      ]) {
        final glass = Color.alphaBlend(
          Tokens.control.withValues(alpha: Glass.tint),
          behind,
        );
        final pill = Color.alphaBlend(
          Tokens.text.withValues(alpha: 0.12),
          glass,
        );
        expect(
          Tokens.contrast(Tokens.soft, glass),
          greaterThanOrEqualTo(ratio),
          reason: 'label over $behind',
        );
        expect(
          Tokens.contrast(selectedTabColor, pill),
          greaterThanOrEqualTo(ratio),
          reason: 'selected label over $behind',
        );
      }
    });
  }

  Widget bar(int index, {bool shown = true}) => Align(
    alignment: Alignment.bottomCenter,
    child: FloatingTabBar(
      items: _items,
      index: index,
      onTap: (_) {},
      shown: shown,
    ),
  );

  BackdropFilter blur(WidgetTester t) =>
      t.widget<BackdropFilter>(find.byType(BackdropFilter));

  testWidgets('the pill slides to the selected tab', (t) async {
    await pumpOn(t, bar(0));
    double pill() => t.getCenter(find.byKey(const Key('tab-pill'))).dx;
    double label(String s) => t.getCenter(find.text(s)).dx;
    expect(pill(), closeTo(label('Today'), 1));

    await t.pumpWidget(
      MaterialApp(theme: buildTheme(), home: Scaffold(body: bar(3))),
    );
    await t.pumpAndSettle();
    expect(pill(), closeTo(label('History'), 1));
  });

  testWidgets('blurs when shown, and not when hidden', (t) async {
    await pumpOn(t, bar(0));
    expect(blur(t).enabled, isTrue);
    await pumpOn(t, bar(0, shown: false));
    expect(blur(t).enabled, isFalse);
  });

  testWidgets('is solid when the phone asks for more contrast', (t) async {
    await pumpOn(
      t,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: bar(0),
        ),
      ),
    );
    expect(blur(t).enabled, isFalse);
  });

  testWidgets('a small button on a card takes the card\'s colour', (t) async {
    Tokens.use('orange');
    await pumpOn(
      t,
      Center(child: OnHero(child: SquareButton(Icons.add, 'Add', () {}))),
    );
    final style = t.widget<IconButton>(find.byType(IconButton)).style!;
    expect(style.foregroundColor!.resolve({}), Tokens.onHero);
  });

  testWidgets('a small button shrinks while it is held', (t) async {
    await pumpOn(t, Center(child: SquareButton(Icons.add, 'Add', () {})));
    double scale() =>
        t.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    expect(scale(), 1);
    final finger = await t.startGesture(t.getCenter(find.byTooltip('Add')));
    await t.pump(const Duration(milliseconds: 150));
    expect(scale(), lessThan(1));
    await finger.up();
    await t.pumpAndSettle();
    expect(scale(), 1);
  });
}
