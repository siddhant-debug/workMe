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
import 'share_origin.dart';
import 'widgets/glass_card.dart';
import 'widgets/round_back_button.dart';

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
          'Your plans, sessions and exercises will be replaced by those in '
          '${p.basename(picked)}. A copy of what is here now is kept first. '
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
      );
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
      appBar: backAppBar('Settings'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          _title('Backup'),
          const SizedBox(height: 8),
          GlassCard(
            radius: 22,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (status != null) _StatusLine(status: status, now: now),
                const SizedBox(height: 6),
                Text(
                  key: const Key('auto-status'),
                  !prefs.autoBackup
                      ? 'Automatic copy: off'
                      : autoDay == null
                      ? 'Automatic copy: none yet. One is made when you '
                            'finish a workout.'
                      : 'Automatic copy: ${agoText(autoDay, now)}, '
                            'on this phone only.',
                  style: const TextStyle(fontSize: 13, color: Tokens.muted),
                ),
                const SizedBox(height: 14),
                Builder(
                  builder: (button) => FilledButton.icon(
                    key: const Key('backup-now'),
                    onPressed: _busy
                        ? null
                        : () {
                            final origin = shareOrigin(button);
                            _run(() => _backUp(origin));
                          },
                    icon: const Icon(Icons.ios_share),
                    label: const Text('Back up now'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      backgroundColor: Tokens.red,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Builder(
                        builder: (button) => OutlinedButton.icon(
                          key: const Key('export-csv'),
                          onPressed: _busy
                              ? null
                              : () {
                                  final origin = shareOrigin(button);
                                  _run(() => _exportCsv(origin));
                                },
                          icon: const Icon(Icons.table_chart_outlined),
                          label: const Text('Export CSV'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('restore'),
                        onPressed: _busy ? null : () => _run(_restore),
                        icon: const Icon(Icons.restore),
                        label: const Text('Restore'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'A backup is one file. Save it to Files or iCloud Drive, or '
                  'send it to yourself. Restore reads that file back. '
                  'iCloud Backup of the whole phone also keeps this app\'s '
                  'data, if you have it turned on.',
                  style: TextStyle(fontSize: 12, color: Tokens.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('auto-switch'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Automatic copy'),
            subtitle: Text(
              'After each finished workout, keeps the last $autoBackupKeep '
              'days inside the app. iCloud Backup of the phone carries them. '
              'It is not the same as a file in Files.',
              style: const TextStyle(fontSize: 12, color: Tokens.muted),
            ),
            value: prefs.autoBackup,
            onChanged: (v) =>
                ref.read(prefsProvider.notifier).setAutoBackup(v),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('restore-auto'),
              onPressed: _busy ? null : () => _run(_restoreAuto),
              icon: const Icon(Icons.history),
              label: const Text('Restore from an automatic copy'),
            ),
          ),
          SwitchListTile(
            key: const Key('reminder-switch'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Remind me to back up'),
            subtitle: Text(
              'On Today, after $backupRemindAfterDays days with new sessions.',
              style: const TextStyle(fontSize: 12, color: Tokens.muted),
            ),
            value: prefs.backupReminder,
            onChanged: (v) =>
                ref.read(prefsProvider.notifier).setBackupReminder(v),
          ),
          const SizedBox(height: 16),
          _title('Workout'),
          SwitchListTile(
            key: const Key('rest-switch'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Rest timer'),
            subtitle: const Text(
              'Count up the rest between sets.',
              style: TextStyle(fontSize: 12, color: Tokens.muted),
            ),
            value: prefs.restTimer,
            onChanged: (v) => ref.read(prefsProvider.notifier).setRestTimer(v),
          ),
          SwitchListTile(
            key: const Key('awake-switch'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Keep screen on'),
            subtitle: const Text(
              'While a workout is open, the screen does not lock.',
              style: TextStyle(fontSize: 12, color: Tokens.muted),
            ),
            value: prefs.keepAwake,
            onChanged: (v) => ref.read(prefsProvider.notifier).setKeepAwake(v),
          ),
          const SizedBox(height: 16),
          _title('About'),
          ListTile(
            key: const Key('privacy'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Privacy policy'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const PrivacyScreen()),
            ),
          ),
          ListTile(
            key: const Key('licences'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: const Text('Licences'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'PlusOne'),
          ),
          Builder(
            builder: (row) => ListTile(
              key: const Key('share-errors'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Share error log'),
              subtitle: const Text(
                'Only for reporting a problem.',
                style: TextStyle(fontSize: 12, color: Tokens.muted),
              ),
              trailing: const Icon(Icons.ios_share),
              onTap: () {
                final origin = shareOrigin(row);
                _run(() => _shareErrors(origin));
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(String text) => Text(
    text.toUpperCase(),
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 1,
      color: Tokens.muted,
    ),
  );
}

String _sessions(int n) => n == 1 ? '1 new session' : '$n new sessions';

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, required this.now});

  final BackupStatus status;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (colour, title, detail) = switch (status.level) {
      BackupLevel.nothingToSave => (
        Tokens.muted,
        'Nothing to back up yet',
        'Log a session first.',
      ),
      BackupLevel.never => (
        Tokens.coral,
        'Never backed up',
        status.sessionsSince == 1
            ? '1 session exists only on this phone.'
            : '${status.sessionsSince} sessions exist only on this phone.',
      ),
      BackupLevel.due => (
        Tokens.coral,
        'Backup due: ${agoText(status.lastAt!, now)}',
        '${_sessions(status.sessionsSince)} not in it.',
      ),
      BackupLevel.ok => (
        Tokens.green,
        'Backed up ${agoText(status.lastAt!, now)}',
        status.sessionsSince == 0
            ? 'Everything is in the backup.'
            : '${_sessions(status.sessionsSince)} since.',
      ),
    };
    return Row(
      key: const Key('backup-status'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(Icons.circle, size: 12, color: colour),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                detail,
                style: const TextStyle(fontSize: 13, color: Tokens.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
