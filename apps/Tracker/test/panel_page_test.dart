import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/panel_page.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  const notch = EdgeInsets.only(top: 47);
  const screen = Key('screen');

  /// The colour of the pixel at [at] of what is on screen.
  Future<Color> pixel(WidgetTester t, Offset at) async {
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(screen));
    return (await t.runAsync(() async {
      final image = await boundary.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final i = (at.dy.toInt() * image.width + at.dx.toInt()) * 4;
      image.dispose();
      return Color.fromARGB(
        data.getUint8(i + 3),
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      );
    }))!;
  }

  Widget boundary(Widget child) => RepaintBoundary(
    key: screen,
    child: ColoredBox(color: Tokens.bg, child: child),
  );

  PanelPage page({
    bool hero = true,
    bool padStatusBar = true,
    int rows = 3,
    double bottomInset = 120,
  }) => PanelPage(
    top: const Text(longName),
    hero: hero ? const Text('hero') : null,
    padStatusBar: padStatusBar,
    bottomInset: bottomInset,
    sheet: [
      for (var i = 0; i < rows; i++) SizedBox(height: 62, child: Text('row $i')),
    ],
  );

  for (final size in phones) {
    for (final text in textScalesOn(size)) {
      testWidgets('fits ${size.width.toInt()}×${size.height.toInt()} '
          'at $text', (t) async {
        await pumpOn(t, page(), size: size, text: text, padding: notch);
        expect(t.takeException(), isNull);
        expectInside(t, find.text(longName), size);
        expect(t.getRect(find.text(longName)).left, Tokens.side);
        expect(t.getRect(find.text('hero')).left, Tokens.side);
        expect(t.getRect(find.text('row 0')).left, Tokens.side);
      });
    }
  }

  testWidgets('the top panel starts below the status bar', (t) async {
    await pumpOn(t, page(), padding: notch);
    expect(t.getRect(find.text(longName)).top, 47 + 12);
    await pumpOn(t, page(padStatusBar: false), padding: notch);
    expect(t.getRect(find.text(longName)).top, 12);
  });

  testWidgets('without a hero the sheet follows the top panel', (t) async {
    await pumpOn(t, page(hero: false));
    expect(find.text('hero'), findsNothing);
    expect(
      t.getRect(find.text('row 0')).top,
      t.getRect(find.text(longName)).bottom + 18 + Tokens.panelRadius,
    );
  });

  testWidgets('the bottom inset is left free', (t) async {
    await pumpOn(t, page(bottomInset: 40));
    final list = t.widget<ListView>(find.byType(ListView));
    expect(list.padding, const EdgeInsets.only(bottom: 40));
  });

  testWidgets('a long sheet is built only as far as it shows', (t) async {
    await pumpOn(t, page(rows: 500));
    expect(find.text('row 0'), findsOneWidget);
    expect(find.text('row 499', skipOffstage: false), findsNothing);
    expect(
      find.textContaining('row ', skipOffstage: false).evaluate().length,
      lessThan(40),
    );
  });

  testWidgets('pulling the page down shows the top colour', (t) async {
    await pumpOn(
      t,
      boundary(page(padStatusBar: false)),
      platform: TargetPlatform.iOS,
    );
    final rest = t.getRect(find.text(longName)).top;
    final drag = await t.startGesture(const Offset(200, 300));
    await drag.moveBy(const Offset(0, 100));
    await drag.moveBy(const Offset(0, 100));
    await t.pump();
    final pulled = t.getRect(find.text(longName)).top - rest;
    expect(pulled, greaterThan(20));
    expect(await pixel(t, const Offset(5, 5)), Tokens.top);
    await drag.up();
    await t.pumpAndSettle();
  });

  testWidgets('the pulled colour stays below a fixed header', (t) async {
    await pumpOn(
      t,
      boundary(
        Column(
          children: [
            const SizedBox(height: 60, width: double.infinity),
            Expanded(child: page(padStatusBar: false)),
          ],
        ),
      ),
      platform: TargetPlatform.iOS,
    );
    final drag = await t.startGesture(const Offset(200, 300));
    await drag.moveBy(const Offset(0, 100));
    await drag.moveBy(const Offset(0, 100));
    await t.pump();
    expect(await pixel(t, const Offset(5, 30)), Tokens.bg);
    expect(await pixel(t, const Offset(5, 65)), Tokens.top);
    await drag.up();
    await t.pumpAndSettle();
  });

  testWidgets('scrolled text cannot slide under the clock', (t) async {
    await pumpOn(t, boundary(page(rows: 50)), padding: notch);
    await t.drag(find.byType(ListView), const Offset(0, -600));
    await t.pumpAndSettle();
    final strip = find.byKey(const Key('status-strip'));
    expect(t.getRect(strip), const Rect.fromLTWH(0, 0, 390, 47));
    for (var y = 1.0; y < 47; y += 3) {
      expect(await pixel(t, Offset(30, y)), Tokens.top);
    }
  });

  testWidgets('no strip under a fixed header or without a notch', (t) async {
    await pumpOn(t, page(padStatusBar: false), padding: notch);
    expect(find.byKey(const Key('status-strip')), findsNothing);
    await pumpOn(t, page());
    expect(find.byKey(const Key('status-strip')), findsNothing);
  });
}
