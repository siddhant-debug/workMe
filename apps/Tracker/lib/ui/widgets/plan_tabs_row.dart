import 'package:flutter/material.dart';

import '../../logic/plan_tabs.dart';
import 'day_picker.dart';
import 'panel_page.dart';

/// "All" (or [allLabel]), then the user's plans, on one sliding line.
/// [selected] is a plan id, null for All.
class PlanTabsRow extends StatelessWidget implements SpansPage {
  const PlanTabsRow(
    this.tabs, {
    super.key,
    required this.selected,
    required this.onSelect,
    this.allLabel = 'All',
    this.glossy = false,
  });

  /// The glassy look on each pill.
  final bool glossy;
  final String allLabel;
  final List<PlanTab> tabs;
  final int? selected;
  final ValueChanged<int?> onSelect;

  /// With one plan, "All" and the plan say the same, so there is no row.
  static bool shows(List<PlanTab> tabs) => tabs.length > 1;

  @override
  Widget build(BuildContext context) => DayPicker(
    [allLabel, for (final t in tabs) t.name],
    keyPrefix: 'plan-tab',
    glossy: glossy,
    selected: 1 + tabs.indexWhere((t) => t.planId == selected),
    onSelect: (i) => onSelect(i == 0 ? null : tabs[i - 1].planId),
  );
}
