import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/outcome_notification_harness.dart';

/// Usage: the entries resume after success
///
/// The sign-in reported success; the app's resume-after-sign-in rule
/// resumed the plugin's entries and the attention notification went away.
Future<void> theEntriesResumeAfterSuccess(WidgetTester tester) async {
  final world = outcomeWorld;
  final controller = world.downloads.controller;
  expect(controller.calls, contains('resume-after-sign-in:${world.pluginId}'));
  expect(controller.current, isNotEmpty);
  for (final item in controller.current) {
    expect(item.entry.state, DownloadEntryState.active);
  }
  expect(world.activeOf(DownloadNotificationType.attention), isEmpty);
}
