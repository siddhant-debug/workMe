import 'dart:ui' show ImageFilter;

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
      // Every ratio that is too low, so one run names them all.
      final low = <String>[];
      for (final (name, behind) in [
        ('page bg', Tokens.bg),
        ('top', Tokens.top),
        ('hero card', Tokens.hero),
        ('white', white),
      ]) {
        final glass = Color.alphaBlend(
          Tokens.control.withValues(alpha: Glass.tint),
          behind,
        );
        final pill = Color.alphaBlend(
          Tokens.text.withValues(alpha: 0.12),
          glass,
        );
        for (final (label, ratio) in [
          ('label', Tokens.contrast(Tokens.soft, glass)),
          ('selected label', Tokens.contrast(selectedTabColor, pill)),
        ]) {
          if (ratio < 4.5) {
            low.add('$label over $name: ${ratio.toStringAsFixed(2)}');
          }
        }
      }
      expect(low, isEmpty);
    });
  }

  test('the bar\'s own colour is nearly opaque', () {
    expect(Glass.tint, 0.90);
  });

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

  testWidgets('only blurs what is behind, without boosting its colour', (
    t,
  ) async {
    await pumpOn(t, bar(0));
    // A colour matrix composed with the blur would not be equal to it.
    expect(blur(t).filter, ImageFilter.blur(sigmaX: 22, sigmaY: 22));
  });

  // The bar's own colour, as painted: the one box with a shadow.
  Color painted(WidgetTester t) => t
      .widgetList<DecoratedBox>(find.byType(DecoratedBox))
      .map((b) => b.decoration)
      .whereType<BoxDecoration>()
      .singleWhere((d) => d.boxShadow != null)
      .color!;

  testWidgets('paints its own colour at the tint, or fully when solid', (
    t,
  ) async {
    await pumpOn(t, bar(0));
    expect(painted(t), Tokens.control.withValues(alpha: Glass.tint));

    await pumpOn(
      t,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: bar(0),
        ),
      ),
    );
    expect(painted(t), Tokens.control);
  });

  testWidgets('stays a plain blur half way through fading out', (t) async {
    await pumpOn(t, bar(0));
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: bar(0, shown: false)),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    // Linear over 200 ms, so half the strength.
    expect(blur(t).filter, ImageFilter.blur(sigmaX: 11, sigmaY: 11));
    await t.pumpAndSettle();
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
