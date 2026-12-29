import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tracker/db/database.dart';
import 'package:tracker/main.dart';
import 'package:tracker/state/providers.dart';
import 'package:tracker/ui/widgets/floating_tab_bar.dart';

void main() {
  testWidgets('tab bar switches the screen title', (tester) async {
    // A phone-sized screen (390 x 844), not the tiny default test surface.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    // Past the first-launch setup.
    await db.putSetting('setupDone', 'on');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) => db),
          // No loading screen.
          timersEnabledProvider.overrideWithValue(false),
        ],
        child: const TrackerApp(),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    // The tab bar spans the screen minus its 16 px margins.
    expect(tester.getSize(find.byType(FloatingTabBar)).width, 358);

    // Today has no title of its own; the word is only the tab label.
    expect(find.text('Today'), findsOneWidget);

    await tester.tap(find.text('History'));
    await tester.pump();

    // "History" is now the title and the tab label.
    expect(find.text('History'), findsNWidgets(2));
    expect(find.text('Today'), findsOneWidget);
  });
}
