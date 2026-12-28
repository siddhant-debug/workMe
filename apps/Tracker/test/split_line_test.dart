import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/theme/tokens.dart';
import 'package:tracker/ui/widgets/split_line.dart';

import 'support/app_font.dart';
import 'support/widget_harness.dart';

void main() {
  setUpAll(loadAppFont);

  // Nine days with names that differ, so each can be found.
  const nine = [
    'Legs',
    'Upper',
    null,
    'Push',
    'Pull',
    null,
    'Arms',
    'Chest and back',
    'Shoulders',
  ];

  /// Today is on screen from end to end.
  void expectToday(WidgetTester t, String name, Size size) {
    final rect = t.getRect(find.text(name));
    expect(rect.left, greaterThanOrEqualTo(Tokens.side - 0.5));
    expect(rect.right, lessThanOrEqualTo(size.width - Tokens.side + 0.5));
  }

  onEveryPhone(
    'a nine day split with today last',
    () => const SplitLine(nine, 8),
    (t, size) => expectToday(t, 'Shoulders', size),
  );

  onEveryPhone(
    'a long day name after other days',
    () => const SplitLine(['Legs', 'Upper', longName, 'Push'], 2),
    (t, size) {
      // Wider than the screen: it starts at the left edge.
      final rect = t.getRect(find.text(longName));
      if (rect.width > size.width - 2 * Tokens.side) {
        expect(rect.left, moreOrLessEquals(Tokens.side, epsilon: 0.5));
      } else {
        expectToday(t, longName, size);
      }
    },
  );

  BorderSide underline(WidgetTester t, Finder name) {
    final box = t.widget<Container>(
      find.ancestor(of: name, matching: find.byType(Container)).first,
    );
    return ((box.decoration! as BoxDecoration).border! as Border).bottom;
  }

  testWidgets('one line, Rest for rest days, today underlined', (t) async {
    await pumpOn(
      t,
      const Column(children: [SplitLine(['Legs', null, 'Push'], 1)]),
    );
    expect(find.text('Rest'), findsOneWidget);
    expect(underline(t, find.text('Rest')).width, 3);
    expect(underline(t, find.text('Rest')).color, Tokens.accent);
    expect(underline(t, find.text('Legs')).color, Colors.transparent);
    final tops = {
      for (final s in ['Legs', 'Rest', 'Push']) t.getRect(find.text(s)).top,
    };
    expect(tops, hasLength(1));
    // A short split spreads over the whole width.
    expect(t.getRect(find.text('Legs')).left, 0);
    expect(t.getRect(find.text('Push')).right, 390);
  });

  testWidgets('the line scrolls to the new day when today moves', (t) async {
    const size = Size(320, 568);
    Widget line(int current) => Column(children: [SplitLine(nine, current)]);
    await pumpOn(t, line(8), size: size);
    expect(t.getRect(find.text('Legs')).left, lessThan(0));
    await pumpOn(t, line(0), size: size);
    expect(t.getRect(find.text('Legs')).left, 0);
  });

  testWidgets('scrolling to today leaves the page where it is', (t) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    await pumpOn(
      t,
      ListView(
        controller: page,
        children: const [
          SizedBox(height: 700),
          SplitLine(nine, 8),
          SizedBox(height: 700),
        ],
      ),
      size: const Size(320, 568),
    );
    expect(page.offset, 0);
  });
}
