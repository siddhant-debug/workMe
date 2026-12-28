import 'dart:ui' show Rect;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// What the app needs from the phone for backups: a place for files, the
/// share sheet and the file picker. Tests replace it with a fake.
abstract class FileTools {
  /// A folder for files made just to be shared.
  Future<String> scratchFolder();

  /// The app's Documents folder, where the database lives.
  Future<String> documentsFolder();

  /// Opens the share sheet. True when the user completed an action (saved to
  /// Files, AirDrop, mail and so on). False when they closed it.
  /// [origin] is where the sheet starts from. An iPad needs it.
  Future<bool> share(String path, {Rect? origin});

  /// Lets the user pick a backup file. Null when they cancel.
  Future<String?> pickBackup();
}

class DeviceFileTools implements FileTools {
  @override
  Future<String> scratchFolder() async =>
      (await getTemporaryDirectory()).path;

  @override
  Future<String> documentsFolder() async =>
      (await getApplicationDocumentsDirectory()).path;

  @override
  Future<bool> share(String path, {Rect? origin}) async {
    final r = await SharePlus.instance.share(
      ShareParams(files: [XFile(path)], sharePositionOrigin: origin),
    );
    return r.status == ShareResultStatus.success;
  }

  @override
  Future<String?> pickBackup() async {
    // No type filter: iOS does not know the .sqlite extension as a file type.
    // file_selector opens only the Files picker. (file_picker also links the
    // music and photo pickers, which would need purpose strings in Info.plist.)
    final f = await openFile();
    return f?.path;
  }
}

final fileToolsProvider = Provider<FileTools>((ref) => DeviceFileTools());
