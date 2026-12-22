import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'theme/tokens.dart';
import 'ui/history_view.dart';
import 'ui/plans_view.dart';
import 'ui/progress_view.dart';
import 'ui/today_view.dart';
import 'ui/widgets/floating_tab_bar.dart';

void main() {
  runApp(const ProviderScope(child: TrackerApp()));
}

class TrackerApp extends StatelessWidget {
  const TrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tracker',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const Shell(),
    );
  }
}

const _tabs = [
  TabItem('Today', Icons.home_outlined),
  TabItem('Workout', Icons.fitness_center),
  TabItem('Progress', Icons.show_chart),
  TabItem('History', Icons.history),
];

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Today draws its own header (date, title, streak).
                if (_index != 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text(
                      _tabs[_index].label,
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.8,
                      ),
                    ),
                  ),
                // Plans live on the Workout tab for now; the other tabs are
                // still empty.
                if (_index == 0)
                  Expanded(
                    child: TodayView(
                      onStart: () => setState(() {
                        _index = 1;
                        _collapsed = false;
                      }),
                    ),
                  ),
                if (_index == 1) const Expanded(child: PlansView()),
                if (_index == 2) const Expanded(child: ProgressView()),
                if (_index == 3) const Expanded(child: HistoryView()),
              ],
            ),
          ),
          // Full bar at the top of a list.
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: IgnorePointer(
              ignoring: _collapsed,
              child: AnimatedOpacity(
                key: const Key('tab-bar-fade'),
                opacity: _collapsed ? 0 : 1,
                duration: const Duration(milliseconds: 200),
                child: FloatingTabBar(
                  items: _tabs,
                  index: _index,
                  onTap: (i) => setState(() {
                    _index = i;
                    _collapsed = false;
                  }),
                ),
              ),
            ),
          ),
          // One round button with the current tab while a list is scrolled.
          Positioned(
            left: 16,
            bottom: 24,
            child: IgnorePointer(
              ignoring: !_collapsed,
              child: AnimatedOpacity(
                key: const Key('tab-circle-fade'),
                opacity: _collapsed ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: CollapsedTabButton(
                  item: _tabs[_index],
                  onTap: () => setState(() => _collapsed = false),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  /// Any list in the current tab: collapsed once it is scrolled away from the
  /// top, expanded again at the top.
  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final collapsed = n.metrics.pixels > 24;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
    return false;
  }
}
