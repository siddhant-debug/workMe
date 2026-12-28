import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/error_log.dart';
import 'data/file_tools.dart';
import 'state/providers.dart';
import 'theme/tokens.dart';
import 'ui/database_error_screen.dart';
import 'ui/history_view.dart';
import 'ui/plans_view.dart';
import 'ui/progress_view.dart';
import 'ui/today_view.dart';
import 'ui/widgets/floating_tab_bar.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _logUncaughtErrors();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Bricolage Grotesque',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  runApp(const ProviderScope(child: TrackerApp()));
}

/// Keeps errors nobody caught in the log that Settings can share.
void _logUncaughtErrors() {
  Future<void> log(Object error, StackTrace? stack) async {
    try {
      final folder = await DeviceFileTools().documentsFolder();
      await appendError(folder, error, stack, DateTime.now());
    } catch (_) {}
  }

  final present = FlutterError.onError;
  FlutterError.onError = (details) {
    present?.call(details);
    log(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log(error, stack);
    return false; // still reported as usual
  };
}

class TrackerApp extends StatelessWidget {
  const TrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PlusOne',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // The app is always dark, so the clock and battery are always light.
      builder: (_, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: child!,
      ),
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

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  int _index = 0;
  bool _collapsed = false;
  late final AppLifecycleListener _lifecycle;
  late DateTime _day;

  DateTime _today() {
    final now = ref.read(clockProvider)();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void initState() {
    super.initState();
    _day = _today();
    _lifecycle = AppLifecycleListener(onResume: _refreshOnNewDay);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Back in the app on another day: the date, the week and "3 days ago"
  /// texts are all out of date.
  void _refreshOnNewDay() {
    final today = _today();
    if (today == _day) return;
    _day = today;
    ref
      ..invalidate(todayStatsProvider)
      ..invalidate(plansProvider)
      ..invalidate(progressOverviewProvider)
      ..invalidate(historyProvider);
  }

  @override
  Widget build(BuildContext context) {
    final database = ref.watch(databaseProvider);
    if (database.hasError && !database.isLoading) {
      return DatabaseErrorScreen(error: database.error!);
    }
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            // The panels of Today and Workout reach behind the status bar.
            top: _index >= 2,
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Today and Workout draw their own top panels.
                if (_index >= 2)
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
