import 'dart:io';

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'database.dart';

/// The app's database: one file in the Documents folder, which iCloud and
/// device backups include.
Future<AppDatabase> openAppDatabase() async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, 'tracker.sqlite'));
  final db = AppDatabase(NativeDatabase.createInBackground(file));
  try {
    await db.seedCatalogueIfEmpty();
    await db.syncCustomMuscles();
  } catch (_) {
    // Let go of the file, so Try again can open it afresh.
    await db.close();
    rethrow;
  }
  return db;
}
