import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/auto_backup.dart';
import '../data/error_log.dart';
import '../data/file_tools.dart';
import '../db/database.dart';
import '../logic/backup.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'privacy_screen.dart';
import 'setup_screen.dart';
import 'share_origin.dart';
import 'widgets/display.dart';
import 'widgets/primary_button.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheen.dart';
import 'widgets/sheet_row.dart';
import 'widgets/square_button.dart';

/// The margin of the cards. Rows sit [_indent] further in, as their text does.
const _side = 12.0;
const _indent = 10.0;
const _cardRadius = 28.0;

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Runs one action at a time, so a double tap cannot start two.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e) {
      _say('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareErrors(Rect? origin) async {
    final tools = ref.read(fileToolsProvider);
    final file = File(errorLogPath(await tools.documentsFolder()));
    if (!file.existsSync()) {
      _say('No errors recorded.');
      return;
    }
    await tools.share(file.path, origin: origin);
  }

  Future<void> _backUp(Rect? origin) async {
    final db = await ref.read(databaseProvider.future);
    final tools = ref.read(fileToolsProvider);
    final now = ref.read(clockProvider)();
    final path = p.join(await tools.scratchFolder(), backupFileName(now));
    await db.exportTo(path);
    final saved = await tools.share(path, origin: origin);
    if (!saved) {
      _say('Not saved. Choose where to keep the file, for example Files.');
      return;
    }
    final sessions = (await db.workoutStartDates()).length;
    await ref.read(prefsProvider.notifier).markBackedUp(now, sessions);
    _say('Backup shared. Check that the file is where you sent it.');
  }

  Future<void> _exportCsv(Rect? origin) async {
    final db = await ref.read(databaseProvider.future);
    final history = await db.history();
    if (history.isEmpty) {
      _say('No sessions to export yet.');
      return;
    }
    final tools = ref.read(fileToolsProvider);
    final now = ref.read(clockProvider)();
    final file = File(p.join(await tools.scratchFolder(), csvFileName(now)));
    file.writeAsStringSync(setsToCsv(history));
    await tools.share(file.path, origin: origin);
  }

  /// One sheet for both ways back: a file, or a copy the app kept.
  Future<void> _restore() async {
    final tools = ref.read(fileToolsProvider);
    final docs = await tools.documentsFolder();
    final files = listAutoBackups(docs);
    final undo = File(beforeRestorePath(docs));
    final canUndo = undo.existsSync();
    if (!mounted) return;
    final now = ref.read(clockProvider)();
    // An empty answer is "From a file": a path is never empty.
    var picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Tokens.bg,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              key: const Key('restore-file'),
              title: const Text('From a file'),
              subtitle: const Text('A backup you saved'),
              onTap: () => Navigator.of(sheet).pop(''),
            ),
            if (canUndo)
              ListTile(
                key: const Key('undo-restore'),
                title: const Text('Before the last restore'),
                subtitle: Text(
                  'Your data as it was, saved '
                  '${agoText(undo.lastModifiedSync(), now)}',
                ),
                onTap: () => Navigator.of(sheet).pop(undo.path),
              ),
            for (final f in files)
              ListTile(
                key: Key('auto-${p.basename(f)}'),
                title: Text(p.basename(f)),
                subtitle: Text(
                  'Automatic copy, ${agoText(autoBackupDay(f)!, now)}',
                ),
                onTap: () => Navigator.of(sheet).pop(f),
              ),
            if (files.isEmpty && !canUndo)
              const ListTile(
                title: Text('No automatic copies yet'),
                subtitle: Text('One is made when you finish a workout.'),
              ),
          ],
        ),
      ),
    );
    if (picked == '') picked = await tools.pickBackup();
    if (picked == null || !mounted) return;
    await _replaceWith(picked);
  }

  Future<void> _replaceWith(String picked) async {
    final tools = ref.read(fileToolsProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Replace everything?'),
        content: Text(
          'Your plans, sessions, exercises, name and training settings will '
          'be replaced by those in ${p.basename(picked)}. A copy of what is '
          'here now is kept first. '
          'To go back to it, tap "Restore" and choose '
          '"Before the last restore".',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const Key('restore-confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final db = await ref.read(databaseProvider.future);
    final docs = await tools.documentsFolder();
    try {
      final r = await db.restoreFrom(
        picked,
        safetyCopyPath: beforeRestorePath(docs),
        // Going back puts the training settings back exactly.
        exactSettings: picked == beforeRestorePath(docs),
      );
      ref.invalidate(prefsProvider);
      await ref.read(prefsProvider.notifier).restoredTo(r.sessions);
      ref
        ..invalidate(catalogueProvider)
        ..invalidate(plansProvider)
        ..invalidate(historyProvider)
        ..invalidate(todayStatsProvider)
        ..invalidate(loggedExercisesProvider)
        ..invalidate(exerciseSessionsProvider);
      _say(
        'Restored ${r.sessions} sessions, ${r.sets} sets and '
        '${r.plans} plans.',
      );
    } on BackupException catch (e) {
      _say(e.message);
    }
  }

  void _open(Widget screen) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsProvider).value ?? const AppPrefs();
    final status = ref.watch(backupStatusProvider).value;
    final autoDay = ref.watch(autoCopyDayProvider).value;
    final now = ref.watch(clockProvider)();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        // One column, so every row exists even when it is off screen.
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            _side,
            12,
            _side,
            32 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  RoundBackButton(),
                  SizedBox(width: 10),
                  Expanded(child: Display('Settings', 34)),
                ],
              ),
              const SizedBox(height: 12),
              _BackupCard(
                status: status,
                now: now,
                onBackUp: _busy
                    ? null
                    : (origin) => _run(() => _backUp(origin)),
              ),
              const SizedBox(height: 8),
              _TrainingCard(
                key: const Key('settings-setup'),
                prefs: prefs,
                onTap: () => _open(const SetupScreen(withPlan: false)),
              ),
              const _Heading('Theme'),
              _Themes(
                onChoose: (id) => ref.read(themeProvider.notifier).choose(id),
              ),
              const _Heading('During a workout'),
              _rows([
                _SwitchRow(
                  switchKey: const Key('rest-switch'),
                  title: 'Rest timer',
                  caption: const Text('Counts up between sets'),
                  value: prefs.restTimer,
                  onChanged: (v) =>
                      ref.read(prefsProvider.notifier).setRestTimer(v),
                ),
                _SwitchRow(
                  switchKey: const Key('awake-switch'),
                  title: 'Keep screen on',
                  caption: const Text('While a workout is open'),
                  value: prefs.keepAwake,
                  onChanged: (v) =>
                      ref.read(prefsProvider.notifier).setKeepAwake(v),
                ),
              ]),
              _Heading(
                'Your data',
                trailing: SquareButton(
                  Icons.info_outline,
                  'About backups',
                  _aboutBackups,
                ),
              ),
              _rows([
                Builder(
                  builder: (row) => SheetRow(
                    'Export CSV',
                    '',
                    key: const Key('export-csv'),
                    captionWidget: const SizedBox.shrink(),
                    onTap: _busy
                        ? null
                        : () {
                            final origin = shareOrigin(row);
                            _run(() => _exportCsv(origin));
                          },
                  ),
                ),
                SheetRow(
                  'Restore',
                  'From a file or an automatic copy',
                  key: const Key('restore'),
                  onTap: _busy ? null : () => _run(_restore),
                ),
                _SwitchRow(
                  switchKey: const Key('auto-switch'),
                  title: 'Automatic copy',
                  caption: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Keeps $autoBackupKeep days, on this phone only',
                      ),
                      Text(
                        key: const Key('auto-status'),
                        !prefs.autoBackup
                            ? 'Automatic copy: off'
                            : autoDay == null
                            ? 'Automatic copy: none yet. One is made when you '
                                  'finish a workout.'
                            : 'Automatic copy: ${agoText(autoDay, now)}, '
                                  'on this phone only.',
                      ),
                    ],
                  ),
                  value: prefs.autoBackup,
                  onChanged: (v) =>
                      ref.read(prefsProvider.notifier).setAutoBackup(v),
                ),
                _SwitchRow(
                  switchKey: const Key('reminder-switch'),
                  title: 'Backup reminder',
                  caption: const Text(
                    'After $backupRemindAfterDays days with new sessions',
                  ),
                  value: prefs.backupReminder,
                  onChanged: (v) =>
                      ref.read(prefsProvider.notifier).setBackupReminder(v),
                ),
              ]),
              const _Heading('About'),
              _rows([
                SheetRow(
                  'Privacy policy',
                  '',
                  key: const Key('privacy'),
                  captionWidget: const SizedBox.shrink(),
                  onTap: () => _open(const PrivacyScreen()),
                ),
                SheetRow(
                  'Licences',
                  '',
                  key: const Key('licences'),
                  captionWidget: const SizedBox.shrink(),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'PlusOne',
                  ),
                ),
                Builder(
                  builder: (row) => SheetRow(
                    'Share error log',
                    'Only for reporting a problem.',
                    key: const Key('share-errors'),
                    tapIcon: Icons.ios_share,
                    onTap: () {
                      final origin = shareOrigin(row);
                      _run(() => _shareErrors(origin));
                    },
                  ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rows(List<Widget> rows) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: _indent),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    ),
  );

  /// The long explanations of the two kinds of backup.
  void _aboutBackups() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _AboutBackups(),
    );
  }
}

/// A section's heading, in line with the rows under it.
class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(_indent, 22, _indent, 4),
    child: SectionHead(title, trailing: trailing),
  );
}

String _sessions(int n) => n == 1 ? '1 new session' : '$n new sessions';

/// The state of the backup, as one big word, with the way to make one.
class _BackupCard extends StatelessWidget {
  const _BackupCard({
    required this.status,
    required this.now,
    required this.onBackUp,
  });

  /// Null while it is being read.
  final BackupStatus? status;
  final DateTime now;
  final void Function(Rect? origin)? onBackUp;

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    final (late, title, detail) = switch (status?.level) {
      null => (false, '', ''),
      BackupLevel.nothingToSave => (
        false,
        'Nothing yet',
        'Log a session first.',
      ),
      BackupLevel.never => (
        true,
        'Never backed up',
        status!.sessionsSince == 1
            ? '1 session exists only on this phone.'
            : '${status.sessionsSince} sessions exist only on this phone.',
      ),
      BackupLevel.due => (
        true,
        'Backup due',
        '${_sessions(status!.sessionsSince)} not in it.',
      ),
      BackupLevel.ok => (
        false,
        'Backed up',
        status!.sessionsSince == 0
            ? 'Everything is in the backup.'
            : '${_sessions(status.sessionsSince)} since.',
      ),
    };
    final at = status?.lastAt;
    final ago = at == null ? '' : agoText(at, now);
    final caption = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: Tokens.bg,
    );
    final fill = late ? Tokens.coral : Tokens.accent;
    return Sheen(
      color: fill,
      radius: _cardRadius,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (status != null)
              Column(
                key: const Key('backup-status'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    children: [
                      Text(detail, style: caption),
                      if (ago.isNotEmpty)
                        Text(
                          '${ago[0].toUpperCase()}${ago.substring(1)}',
                          style: caption,
                        ),
                    ],
                  ),
                  Display(title, 68, color: Tokens.bg),
                ],
              ),
            const SizedBox(height: 8),
            Builder(
              builder: (button) => PrimaryButton(
                key: const Key('backup-now'),
                'Back up now',
                onBackUp == null ? null : () => onBackUp!(shareOrigin(button)),
                background: Tokens.bg,
                foreground: Tokens.text,
                height: 52,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The way to the name and the training numbers, which it sums up.
class _TrainingCard extends StatelessWidget {
  const _TrainingCard({super.key, required this.prefs, required this.onTap});

  final AppPrefs prefs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final sets = prefs.sets == 1 ? '1 set' : '${prefs.sets} sets';
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Sheen(
          color: Tokens.hero,
          radius: _cardRadius,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'You and your training',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Tokens.onHero,
                        ),
                      ),
                      Text(
                        '$sets of ${prefs.repsLow} to ${prefs.repsHigh}, '
                        '${prefs.weeklyGoal} workouts a week',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: Tokens.onHero,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Tokens.onHero),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The colour themes as tiles, three to a row, two where the text is large.
class _Themes extends StatelessWidget {
  const _Themes({required this.onChoose});

  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final columns = MediaQuery.textScalerOf(context).scale(1) > 1.5 ? 2 : 3;
    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final palette in Tokens.palettes)
            SizedBox(
              width: (constraints.maxWidth - 8 * (columns - 1)) / columns,
              child: _ThemeTile(
                key: Key('theme-${palette.id}'),
                palette: palette,
                chosen: palette.id == Tokens.palette.id,
                onTap: () => onChoose(palette.id),
              ),
            ),
        ],
      ),
    );
  }
}

/// One colour theme: its card colour with a dot of its accent, and its name.
/// The one in use is outlined.
class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    super.key,
    required this.palette,
    required this.chosen,
    required this.onTap,
  });

  final Palette palette;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final round = BorderRadius.circular(22);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: chosen,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            foregroundDecoration: BoxDecoration(
              borderRadius: round,
              border: chosen ? Border.all(color: Tokens.text, width: 3) : null,
            ),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Tokens.control,
              borderRadius: round,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 58,
                  color: palette.hero,
                  alignment: Alignment.bottomRight,
                  padding: const EdgeInsets.all(10),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      // Where the accent is the card's colour, the
                      // background shows instead.
                      color: palette.accent == palette.hero
                          ? palette.bg
                          : palette.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 9, 6, 10),
                  child: Text(
                    palette.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A switch drawn like the other rows.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.title,
    required this.caption,
    required this.value,
    required this.onChanged,
  });

  /// On the switch itself, not on the line around it.
  final Key switchKey;
  final String title;
  final Widget caption;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Tokens.line, width: 1.5)),
      ),
      child: SwitchListTile(
        key: switchKey,
        contentPadding: EdgeInsets.zero,
        minTileHeight: 62,
        title: Text(
          title,
          style: const TextStyle(
            fontFamily: Tokens.font,
            fontSize: 17,
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: DefaultTextStyle.merge(
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: Tokens.muted,
          ),
          child: caption,
        ),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

class _AboutBackups extends StatelessWidget {
  const _AboutBackups();

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(Tokens.side, 24, Tokens.side, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHead('About backups'),
          Text(
            'A backup is one file. Save it to Files or iCloud Drive, or '
            'send it to yourself. Restore reads that file back. '
            'iCloud Backup of the whole phone also keeps this app\'s '
            'data, if you have it turned on.',
          ),
          SizedBox(height: 14),
          Text(
            'After each finished workout, keeps the last $autoBackupKeep '
            'days inside the app. iCloud Backup of the phone carries them. '
            'It is not the same as a file in Files.',
          ),
        ],
      ),
    );
  }
}
