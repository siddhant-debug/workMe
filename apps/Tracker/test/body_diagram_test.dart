import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/data/muscles.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/body_diagram.dart';

void main() {
  Future<void> pump(WidgetTester t, Widget w) => t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SizedBox(height: 340, child: w),
      ),
    ),
  );

  testWidgets('shows a front and a back view', (t) async {
    await pump(t, const BodyDiagram());
    expect(find.byKey(const Key('body-front')), findsOneWidget);
    expect(find.byKey(const Key('body-back')), findsOneWidget);
    expect(find.text('FRONT VIEW'), findsOneWidget);
    expect(find.text('BACK VIEW'), findsOneWidget);
  });

  testWidgets('paints with every muscle highlighted and no errors', (t) async {
    await pump(t, BodyDiagram(primary: Muscle.values));
    expect(t.takeException(), isNull);
  });
}
