import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: {3} entries need attention for the same plugin sign-in
///
/// Also one entry of another plugin that needs the same fix: it must not
/// resume.
Future<void> entriesNeedAttentionForTheSamePluginSignin(
  WidgetTester tester,
  num param1,
) async {
  final s = downloadsScenario;
  s.controller.set([
    for (var i = 0; i < param1.toInt(); i++)
      s.item(
        'Book ${i + 1}',
        state: DownloadEntryState.needsAttention,
        percent: 10 * (i + 1),
        reason: 'auth-required',
        fix: DownloadManager.signInFix,
      ),
    s.item(
      'Other plugin book',
      state: DownloadEntryState.needsAttention,
      reason: 'auth-required',
      fix: DownloadManager.signInFix,
      pluginId: 'gutenberg',
    ),
  ]);
}
