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
import 'widgets/hero_caption.dart';
import 'widgets/panel_page.dart';
import 'widgets/primary_button.dart';
import 'widgets/round_back_button.dart';
import 'widgets/section_head.dart';
import 'widgets/sheet_row.dart';
import 'widgets/square_button.dart';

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

  Future<void> _restore() async {
    final tools = ref.read(fileToolsProvider);
    final picked = await tools.pickBackup();
    if (picked == null || !mounted) return;
    await _replaceWith(picked);
  }

  /// Lists the automatic copies and restores the one the user taps.
  Future<void> _restoreAuto() async {
    final tools = ref.read(fileToolsProvider);
    final docs = await tools.documentsFolder();
    final files = listAutoBackups(docs);
    final undo = File(beforeRestorePath(docs));
    final canUndo = undo.existsSync();
    if (!mounted) return;
    if (files.isEmpty && !canUndo) {
      _say('No automatic copies yet. One is made when you finish a workout.');
      return;
    }
    final now = ref.read(clockProvider)();
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Tokens.bg,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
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
                subtitle: Text(agoText(autoBackupDay(f)!, now)),
                onTap: () => Navigator.of(sheet).pop(f),
              ),
          ],
        ),
      ),
    );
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
          'To go back to it, tap "Restore from an automatic copy" and choose '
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

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(prefsProvider).value ?? const AppPrefs();
    final status = ref.watch(backupStatusProvider).value;
    final autoDay = ref.watch(autoCopyDayProvider).value;
    final now = ref.watch(clockProvider)();
    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const Row(
          children: [
            RoundBackButton(),
            SizedBox(width: 12),
            Expanded(child: Display('Settings', 34)),
          ],
        ),
        hero: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (status != null) _StatusLine(status: status, now: now),
            const SizedBox(height: 14),
            Builder(
              builder: (button) => PrimaryButton(
                key: const Key('backup-now'),
                'Back up now',
                _busy
                    ? null
                    : () {
                        final origin = shareOrigin(button);
                        _run(() => _backUp(origin));
                      },
                icon: Icons.ios_share,
              ),
            ),
          ],
        ),
        // One column, so every row exists even when it is off screen.
        sheet: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SheetRow(
                'You and your training',
                '',
                key: const Key('settings-setup'),
                captionWidget: const SizedBox.shrink(),
                first: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SetupScreen(withPlan: false),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              SectionHead(
                'Your data',
                trailing: SquareButton(
                  Icons.info_outline,
                  'About backups',
                  _aboutBackups,
                ),
              ),
              Builder(
                builder: (row) => SheetRow(
                  'Export CSV',
                  '',
                  key: const Key('export-csv'),
                  captionWidget: const SizedBox.shrink(),
                  first: true,
                  onTap: _busy
                      ? null
                      : () {
                          final origin = shareOrigin(row);
                          _run(() => _exportCsv(origin));
                        },
                ),
              ),
              SheetRow(
                'Restore from a file',
                '',
                key: const Key('restore'),
                captionWidget: const SizedBox.shrink(),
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
              SheetRow(
                'Restore from an automatic copy',
                '',
                key: const Key('restore-auto'),
                captionWidget: const SizedBox.shrink(),
                onTap: _busy ? null : () => _run(_restoreAuto),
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
              const SizedBox(height: 22),
              const SectionHead('During a workout'),
              _SwitchRow(
                switchKey: const Key('rest-switch'),
                title: 'Rest timer',
                caption: const Text('Counts up between sets'),
                first: true,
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
              const SizedBox(height: 22),
              const SectionHead('Theme'),
              for (final (i, palette) in Tokens.palettes.indexed)
                _ThemeRow(
                  key: Key('theme-${palette.id}'),
                  palette: palette,
                  chosen: palette.id == Tokens.palette.id,
                  first: i == 0,
                  onTap: () =>
                      ref.read(themeProvider.notifier).choose(palette.id),
                ),
              const SizedBox(height: 22),
              const SectionHead('About'),
              SheetRow(
                'Privacy policy',
                '',
                key: const Key('privacy'),
                captionWidget: const SizedBox.shrink(),
                first: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PrivacyScreen(),
                  ),
                ),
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
            ],
          ),
        ],
      ),
    );
  }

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

String _sessions(int n) => n == 1 ? '1 new session' : '$n new sessions';

/// The state of the backup: a caption above one big word.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, required this.now});

  final BackupStatus status;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (colour, title, detail) = switch (status.level) {
      BackupLevel.nothingToSave => (
        Tokens.onHero,
        'Nothing yet',
        'Log a session first.',
      ),
      BackupLevel.never => (
        Tokens.onCard(Tokens.coral),
        'Never backed up',
        status.sessionsSince == 1
            ? '1 session exists only on this phone.'
            : '${status.sessionsSince} sessions exist only on this phone.',
      ),
      BackupLevel.due => (
        Tokens.onCard(Tokens.coral),
        'Backup due',
        '${_sessions(status.sessionsSince)} not in it.',
      ),
      BackupLevel.ok => (
        Tokens.heroAccent,
        'Backed up',
        status.sessionsSince == 0
            ? 'Everything is in the backup.'
            : '${_sessions(status.sessionsSince)} since.',
      ),
    };
    final at = status.lastAt;
    final ago = at == null ? '' : agoText(at, now);
    return Column(
      key: const Key('backup-status'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroCaption(
          detail,
          ago.isEmpty ? '' : '${ago[0].toUpperCase()}${ago.substring(1)}',
        ),
        Display(title, 132, color: colour),
      ],
    );
  }
}

/// One colour theme: its name, its colours and a tick when it is the one in
/// use.
class _ThemeRow extends StatelessWidget {
  const _ThemeRow({
    super.key,
    required this.palette,
    required this.chosen,
    required this.first,
    required this.onTap,
  });

  final Palette palette;
  final bool chosen;

  /// The first row has no line above it.
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: chosen,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(
                top: first
                    ? BorderSide.none
                    : BorderSide(color: Tokens.line, width: 1.5),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    palette.name,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final colour in [palette.bg, palette.hero, palette.accent])
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: BoxDecoration(
                      color: colour,
                      shape: BoxShape.circle,
                      // Seen even where it is the screen's own colour.
                      border: Border.all(color: Tokens.muted),
                    ),
                  ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 22,
                  child: chosen
                      ? Icon(Icons.check, size: 22, color: Tokens.accent)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A switch drawn like the other rows of the sheet.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.switchKey,
    required this.title,
    required this.caption,
    required this.value,
    required this.onChanged,
    this.first = false,
  });

  /// On the switch itself, not on the line around it.
  final Key switchKey;
  final String title;
  final Widget caption;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// The first row has no line above it.
  final bool first;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: first
              ? BorderSide.none
              : BorderSide(color: Tokens.line, width: 1.5),
        ),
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
