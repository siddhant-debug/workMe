import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:tracker/main.dart';

/// Makes Push, Pull and Legs plans and logs one session of each, and leaves
/// them in the database. Used to check that data survives closing the app
/// and reinstalling. Simulator only.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('seed push / pull / legs and log sets', (t) async {
    await t.pumpWidget(const ProviderScope(child: TrackerApp()));
    await t.pumpAndSettle(const Duration(seconds: 2));

    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle(const Duration(milliseconds: 500));
    }

    /// With no plans there is no switch, only the New plan card.
    Future<void> showPlans() async {
      final plans = find.byKey(const Key('workout-tab-plans'));
      if (plans.evaluate().isNotEmpty) await tap(plans);
    }

    const days = {
      'PERSIST Push': 'Barbell bench press',
      'PERSIST Pull': 'Lat pulldown',
      'PERSIST Legs': 'Leg press',
    };

    for (final e in days.entries) {
      await tap(find.text('Workout').last);
      await showPlans();
      await tap(find.byKey(const Key('new-plan')));
      await t.enterText(find.byKey(const Key('planName')), e.key);
      await t.dragUntilVisible(
        find.text(e.value).hitTestable(),
        find.byType(ListView).first,
        const Offset(0, -200),
      );
      await tap(find.text(e.value));
      await tap(find.text('Save plan'));
      await showPlans();

      debugPrint('LISTVIEWS ${find.byType(ListView).evaluate().length} '
          'START ${find.byTooltip('Start ${e.key}').evaluate().length} '
          'SAVE ${find.text('Save plan').evaluate().length}');
      for (var i = 0;
          i < 8 && find.byTooltip('Start ${e.key}').evaluate().isEmpty;
          i++) {
        await t.drag(find.byType(ListView).last, const Offset(0, -300));
        await t.pumpAndSettle();
      }
      await tap(find.byTooltip('Start ${e.key}'));
      await tap(find.byTooltip('Weight up'));
      await tap(find.byTooltip('Weight up'));
      await tap(find.textContaining(RegExp('^Log ')));
      await tap(find.byTooltip('Reps down'));
      await tap(find.textContaining(RegExp('^Log ')));
      await tap(find.byKey(const Key('finish-button')));
      await tap(find.byKey(const Key('finish-confirm')));
      await tap(find.byKey(const Key('finished-done')));
    }

    await tap(find.text('History').last);
    expect(find.textContaining('Barbell bench press'), findsWidgets);
    expect(find.textContaining('Lat pulldown'), findsWidgets);
    expect(find.textContaining('Leg press'), findsWidgets);
  });
}
