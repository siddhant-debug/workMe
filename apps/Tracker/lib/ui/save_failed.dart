import 'package:flutter/material.dart';

import '../data/error_log.dart';
import '../data/file_tools.dart';

const notSavedText = 'Not saved. Check free storage and try again.';

/// Tells the user a write failed, and records why. Both arguments are taken
/// by the caller while its screen is still open.
Future<void> saveFailed(
  ScaffoldMessengerState messenger,
  FileTools tools,
  Object error,
  StackTrace stack,
) async {
  messenger
    ..hideCurrentSnackBar()
    // It can cover the main button, so it can be closed at once.
    ..showSnackBar(
      const SnackBar(content: Text(notSavedText), showCloseIcon: true),
    );
  try {
    final folder = await tools.documentsFolder();
    await appendError(folder, error, stack, DateTime.now());
  } catch (_) {}
}
