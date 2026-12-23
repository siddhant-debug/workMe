import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/database.dart';

/// How many daily copies the app keeps.
const autoBackupKeep = 7;

String autoBackupFolder(String documents) => p.join(documents, 'auto-backups');

/// The copy of the data made just before the last restore.
String beforeRestorePath(String documents) =>
    p.join(documents, 'before-restore.sqlite');

String _two(int n) => n.toString().padLeft(2, '0');

/// One file per day: a second workout the same day replaces that day's copy.
String autoBackupName(DateTime now) =>
    'auto-${now.year}-${_two(now.month)}-${_two(now.day)}.sqlite';

/// The day a copy was made, read from its file name. Null if it is not one.
DateTime? autoBackupDay(String path) {
  final m = RegExp(
    r'^auto-(\d{4})-(\d{2})-(\d{2})\.sqlite$',
  ).firstMatch(p.basename(path));
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

/// The copies in the folder, newest first.
List<String> listAutoBackups(String documents) {
  final dir = Directory(autoBackupFolder(documents));
  if (!dir.existsSync()) return [];
  final days = <String, DateTime>{
    for (final f in dir.listSync().whereType<File>())
      if (autoBackupDay(f.path) != null) f.path: autoBackupDay(f.path)!,
  };
  return days.keys.toList()..sort((a, b) => days[b]!.compareTo(days[a]!));
}

/// Saves a copy of the database for today and removes copies beyond the
/// last [autoBackupKeep]. Returns the path of the new copy.
Future<String> writeAutoBackup(
  AppDatabase db,
  String documents,
  DateTime now,
) async {
  Directory(autoBackupFolder(documents)).createSync(recursive: true);
  final path = p.join(autoBackupFolder(documents), autoBackupName(now));
  await db.exportTo(path);
  for (final old in listAutoBackups(documents).skip(autoBackupKeep)) {
    File(old).deleteSync();
  }
  return path;
}
