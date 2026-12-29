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
import 'ui/setup_screen.dart';
import 'ui/splash_screen.dart';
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

class TrackerApp extends ConsumerWidget {
  const TrackerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider).value;
    if (theme != null && Tokens.use(theme)) _repaint(context as Element);
    return MaterialApp(
      title: 'PlusOne',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      // The app is always dark, so the clock and battery are always light.
      builder: (_, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: _WithSplash(child: child!),
      ),
      home: const _Home(),
    );
  }

  /// Colours are read while building, so every widget under the app builds
  /// again, const ones too. Screens and what they hold stay as they are.
  void _repaint(Element app) {
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    app.visitChildren(visit);
  }
}

/// The loading screen over the app, once, as it starts.
class _WithSplash extends ConsumerStatefulWidget {
  const _WithSplash({required this.child});

  final Widget child;

  @override
  ConsumerState<_WithSplash> createState() => _WithSplashState();
}

class _WithSplashState extends ConsumerState<_WithSplash> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    // With Reduce Motion it is skipped for good, not put off.
    if (MediaQuery.disableAnimationsOf(context)) _done = true;
    final show = !_done && ref.watch(splashEnabledProvider);
    Widget? splash;
    if (show) {
      final theme = ref.watch(themeProvider);
      // Plain, like the launch image, until the saved theme is read.
      splash = theme.hasValue || theme.hasError
          ? SplashScreen(onDone: () => setState(() => _done = true))
          : const ColoredBox(color: Color(0xFF0E0E0E));
    }
    return Stack(fit: StackFit.expand, children: [widget.child, ?splash]);
  }
}

/// Setup on a fresh install, else the app.
class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final first = ref.watch(firstLaunchProvider);
    // The app shows what is wrong with a database that will not open.
    if (first.hasError) return const Shell();
    return switch (first.value) {
      null => const Scaffold(),
      false => const Shell(),
      true =>
        ref.watch(prefsProvider.select((p) => p.value?.setupDone ?? false))
            ? const Shell()
            : const SetupScreen(),
    };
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
          // Each tab draws its own panels, which reach behind the status bar.
          switch (_index) {
            0 => TodayView(
              onStart: () => setState(() {
                _index = 1;
                _collapsed = false;
              }),
            ),
            1 => const PlansView(),
            2 => const ProgressView(),
            _ => const HistoryView(),
          },
          // Full bar at the top of a list.
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: IgnorePointer(
              ignoring: _collapsed,
              child: FloatingTabBar(
                shown: !_collapsed,
                fadeKey: const Key('tab-bar-fade'),
                items: _tabs,
                index: _index,
                onTap: (i) => setState(() {
                  _index = i;
                  _collapsed = false;
                }),
              ),
            ),
          ),
          // One round button with the current tab while a list is scrolled.
          Positioned(
            left: 16,
            bottom: 24,
            child: IgnorePointer(
              ignoring: !_collapsed,
              child: CollapsedTabButton(
                shown: _collapsed,
                fadeKey: const Key('tab-circle-fade'),
                item: _tabs[_index],
                onTap: () => setState(() => _collapsed = false),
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
