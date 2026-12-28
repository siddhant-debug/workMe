import 'dart:io';

import 'package:path/path.dart' as p;

/// Errors are kept in one small file on the phone. It leaves the phone only
/// when the user shares it from Settings.
const errorLogLimit = 64 * 1024;

String errorLogPath(String folder) => p.join(folder, 'errors.log');

/// Adds one error. The oldest entries are dropped to stay under
/// [errorLogLimit]. Never throws: logging must not cause a second failure.
Future<void> appendError(
  String folder,
  Object error,
  StackTrace? stack,
  DateTime now,
) async {
  try {
    final file = File(errorLogPath(folder));
    final old = file.existsSync() ? file.readAsStringSync() : '';
    final trace = stack == null
        ? ''
        : '${stack.toString().split('\n').take(12).join('\n')}\n';
    var text = '$old${now.toIso8601String()} $error\n$trace';
    if (text.length > errorLogLimit ~/ 2) {
      text = text.substring(text.length - errorLogLimit ~/ 2);
    }
    file.writeAsStringSync(text);
  } catch (_) {}
}
