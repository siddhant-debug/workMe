import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/privacy_screen.dart';

void main() {
  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(1200, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(theme: buildTheme(), home: const PrivacyScreen()),
    );
  }

  testWidgets('the screen shows the link to the published policy', (t) async {
    await pump(t);
    expect(
      find.text('https://siddhant-debug.github.io/workMe/privacy.html'),
      findsOneWidget,
    );
  });

  testWidgets('questions point to the support page', (t) async {
    await pump(t);
    expect(
      find.textContaining(
        'https://siddhant-debug.github.io/workMe/support.html',
      ),
      findsOneWidget,
    );
  });
}
