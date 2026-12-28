import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'widgets/round_back_button.dart';

/// Where the policy is published. Empty until there is such a page; the link
/// is shown once it is filled in.
const privacyUrl = '';

const _policy = [
  (
    'What is stored',
    'Your plans, sessions, notes and settings. Everything stays on your phone. '
        'There is no account, and nothing is sent to us or to anyone else.',
  ),
  (
    'Backups',
    'If iCloud Backup or device backup is on, it includes this app\'s data. '
        'That is between you and Apple.',
  ),
  (
    'Sharing',
    'A backup, a CSV export or the error log leaves the phone only when you '
        'share it, and goes only where you send it.',
  ),
  (
    'No tracking',
    'No ads, no analytics and no tracking.',
  ),
  (
    'Deleting',
    'Deleting the app deletes its data from this phone.',
  ),
  (
    'Questions',
    'Use the support link on the app\'s App Store page.',
  ),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: backAppBar('Privacy'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          for (final (title, text) in _policy) ...[
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(text, style: const TextStyle(color: Tokens.soft)),
          ],
          if (privacyUrl.isNotEmpty) ...[
            const SizedBox(height: 18),
            const SelectableText(privacyUrl),
          ],
        ],
      ),
    );
  }
}
