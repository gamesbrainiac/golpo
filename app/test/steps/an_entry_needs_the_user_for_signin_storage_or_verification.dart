import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';
import '../support/plugin_ui_harness.dart';

/// Usage: an entry needs the user for sign-in, storage or verification
///
/// One entry of each, each from its own plugin.
Future<void> anEntryNeedsTheUserForSigninStorageOrVerification(
  WidgetTester tester,
) async {
  final world = outcomeWorld..background = true;
  for (final name in ['LibriVox', 'Mock Store', 'Gutenberg']) {
    pluginScenario.plugin(name);
  }
  await startOutcomeApp(tester);
  final items = [
    world.item('Dracula', pluginId: 'librivox', source: 'LibriVox'),
    world.item('Emma', pluginId: 'mock-store', source: 'Mock Store'),
    world.item('Ivanhoe', pluginId: 'gutenberg', source: 'Gutenberg'),
  ];
  await setOutcomeQueue(tester, items);
  await setOutcomeQueue(tester, [
    world.moved(
      items[0],
      DownloadEntryState.needsAttention,
      reason: 'auth-required',
      fix: DownloadManager.signInFix,
    ),
    world.moved(
      items[1],
      DownloadEntryState.needsAttention,
      reason: 'low-storage',
    ),
    world.moved(
      items[2],
      DownloadEntryState.needsAttention,
      reason: 'verify-failed',
      fix: DownloadManager.retryFix,
    ),
  ]);
}
