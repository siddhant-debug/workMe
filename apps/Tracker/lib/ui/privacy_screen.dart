import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'widgets/panel_page.dart';
import 'widgets/pushed_top.dart';

/// Where the policy and the support page are published, from site/.
const privacyUrl = 'https://siddhant-debug.github.io/workMe/privacy.html';
const _supportUrl = 'https://siddhant-debug.github.io/workMe/support.html';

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
    'A backup, a CSV export, the error log or your data file leaves the phone '
        'only when you share it, and goes only where you send it.',
  ),
  ('No tracking', 'No ads, no analytics and no tracking.'),
  ('Deleting', 'Deleting the app deletes its data from this phone.'),
  ('Questions', 'See the support page: $_supportUrl'),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PanelPage(
        bottomInset: 40,
        top: const PushedTop('Privacy'),
        sheet: [
          for (final (i, (title, text)) in _policy.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(
                  top: i == 0
                      ? BorderSide.none
                      : BorderSide(color: Tokens.line, width: 1.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Tokens.soft,
                    ),
                  ),
                ],
              ),
            ),
          const SelectableText(privacyUrl),
        ],
      ),
    );
  }
}
