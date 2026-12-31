import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/primary_button.dart';
import 'package:tracker/ui/widgets/sheen.dart';

void main() {
  tearDown(() => Tokens.use(null));

  group('the fade', () {
    for (final palette in Tokens.palettes) {
      test('goes from lighter to darker and stays readable, ${palette.id}', () {
        Tokens.use(palette.id);
        final accented = Tokens.contrast(Tokens.bg, Tokens.hero) < 1.5;
        final fill = accented ? Tokens.accent : Tokens.bg;
        final label = accented ? Tokens.bg : Tokens.text;
        // Each box with what is written on it.
        for (final (name, box, ink) in [
          ('panel', Tokens.hero, Tokens.onHero),
          ('log button', fill, label),
          ('round button', Tokens.bg, Tokens.accent),
          ('finish', Tokens.control, Tokens.text),
        ]) {
          final fade = Sheen.decoration(box, 20).gradient! as LinearGradient;
          expect(
            fade.colors.first.computeLuminance(),
            greaterThan(box.computeLuminance()),
            reason: '$name, top',
          );
          expect(fade.colors[1], box, reason: '$name, middle');
          expect(
            fade.colors.last.computeLuminance(),
            lessThan(box.computeLuminance()),
            reason: '$name, bottom',
          );
          for (final c in fade.colors) {
            expect(
              Tokens.contrast(ink, c),
              greaterThanOrEqualTo(3),
              reason: '$name in ${palette.id}',
            );
          }
        }
      });
    }
  });

  testWidgets('a glossy button still changes while it is pressed', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              for (final (name, color) in [
                ('Light', const Color(0xFFD6FF3F)),
                ('Dark', const Color(0xFF0E0E0E)),
              ])
                PrimaryButton(name, () {}, glossy: true, background: color),
            ],
          ),
        ),
      ),
    );
    for (final name in ['Light', 'Dark']) {
      final sheen = find.descendant(
        of: find.widgetWithText(FilledButton, name),
        matching: find.byType(Sheen),
      );
      final rest = t.widget<Sheen>(sheen).color;
      final press = await t.startGesture(t.getCenter(find.text(name)));
      await t.pump(const Duration(milliseconds: 150));
      expect(t.widget<Sheen>(sheen).color, isNot(rest), reason: name);
      await press.up();
      await t.pumpAndSettle();
      expect(t.widget<Sheen>(sheen).color, rest, reason: name);
    }
  });

  testWidgets('only a glossy main button has it', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PrimaryButton('Plain', () {}),
              PrimaryButton(
                'Glossy',
                () {},
                glossy: true,
                background: Tokens.accent,
              ),
            ],
          ),
        ),
      ),
    );
    Finder sheenIn(String label) => find.descendant(
      of: find.widgetWithText(FilledButton, label),
      matching: find.byType(Sheen),
    );
    expect(sheenIn('Plain'), findsNothing);
    expect(sheenIn('Glossy'), findsOneWidget);
    expect(t.widget<Sheen>(sheenIn('Glossy')).color, Tokens.accent);
  });
}
