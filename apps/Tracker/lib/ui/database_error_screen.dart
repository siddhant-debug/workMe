import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/file_tools.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'share_origin.dart';
import 'widgets/panel_page.dart';

/// Shown instead of the app when the database will not open. The one thing
/// that must not happen is that the user deletes the app, and the log with it.
class DatabaseErrorScreen extends ConsumerWidget {
  const DatabaseErrorScreen({super.key, required this.error});

  final Object error;

  Future<void> _share(BuildContext context, WidgetRef ref) async {
    final tools = ref.read(fileToolsProvider);
    final messenger = ScaffoldMessenger.of(context);
    final origin = shareOrigin(context);
    try {
      final file = File(p.join(await tools.documentsFolder(), 'tracker.sqlite'));
      if (!file.existsSync()) {
        messenger.showSnackBar(
          const SnackBar(content: Text('There is no data file yet.')),
        );
        return;
      }
      await tools.share(file.path, origin: origin);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not share: $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const Padding(
          padding: EdgeInsets.only(top: 24),
          child: Text(
            'Your log could not be opened',
            style: TextStyle(
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.19,
              height: 1.05,
            ),
          ),
        ),
        sheet: [
          const Text(
            'Do not delete the app: that deletes your workouts and the '
            'automatic copies. Try again, and if it still fails, save your '
            'data file somewhere safe.',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: Tokens.soft,
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('db-retry'),
            onPressed: () => ref.invalidate(databaseProvider),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(58),
              textStyle: const TextStyle(
                fontFamily: Tokens.font,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Try again'),
          ),
          const SizedBox(height: 10),
          Builder(
            builder: (button) => OutlinedButton(
              key: const Key('db-share'),
              onPressed: () => _share(button, ref),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              child: const Text('Share my data file'),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            '$error',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Tokens.muted,
            ),
          ),
        ],
      ),
    );
  }
}
