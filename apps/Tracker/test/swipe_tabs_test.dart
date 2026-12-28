// A sideways swipe moves between the plan tabs.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/logic/plan_tabs.dart';
import 'package:tracker/ui/widgets/swipe_tabs.dart';

void main() {
  const tabs = <PlanTab>[
    (planId: 1, name: 'Upper', exerciseIds: []),
    (planId: 2, name: 'Lower', exerciseIds: []),
  ];

  late int? selected;

  Future<void> pump(WidgetTester t, [List<PlanTab> shown = tabs]) async {
    selected = null;
    await t.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => SwipeTabs(
            shown,
            selected: selected,
            onSelect: (id) => setState(() => selected = id),
            child: ListView(
              children: const [SizedBox(height: 2000, child: Text('page'))],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> swipe(WidgetTester t, double dx) async {
    await t.fling(find.byType(ListView), Offset(dx, 0), 1000);
    await t.pumpAndSettle();
  }

  testWidgets('left goes on, right goes back, and it stops at the ends', (
    t,
  ) async {
    await pump(t);
    await swipe(t, 200);
    expect(selected, isNull);
    await swipe(t, -200);
    expect(selected, 1);
    await swipe(t, -200);
    expect(selected, 2);
    await swipe(t, -200);
    expect(selected, 2);
    await swipe(t, 200);
    expect(selected, 1);
  });

  testWidgets('a slow drag across counts, a wobble does not', (t) async {
    await pump(t);
    await t.timedDrag(
      find.byType(ListView),
      const Offset(-40, 0),
      const Duration(seconds: 1),
    );
    await t.pumpAndSettle();
    expect(selected, isNull);
    await t.timedDrag(
      find.byType(ListView),
      const Offset(-150, 0),
      const Duration(seconds: 1),
    );
    await t.pumpAndSettle();
    expect(selected, 1);
  });

  testWidgets('scrolling up and down changes nothing', (t) async {
    await pump(t);
    await t.fling(find.byType(ListView), const Offset(-20, -300), 1000);
    await t.pumpAndSettle();
    expect(selected, isNull);
  });

  testWidgets('with one plan there is nothing to swipe to', (t) async {
    await pump(t, [tabs.first]);
    await swipe(t, -200);
    expect(selected, isNull);
  });
}
