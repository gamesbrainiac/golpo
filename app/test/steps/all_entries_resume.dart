import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';

/// Usage: all {3} entries resume
///
/// One sign-in for the plugin resumed its [param1] entries and none of the
/// other plugin's.
Future<void> allEntriesResume(WidgetTester tester, num param1) async {
  final s = downloadsScenario;
  expect(s.signIns, ['librivox']);
  final items = s.controller.current;
  final resumed = [
    for (final i in items)
      if (i.entry.pluginId == 'librivox' &&
          i.entry.state == DownloadEntryState.active)
        i,
  ];
  expect(resumed, hasLength(param1.toInt()));
  final other = items.singleWhere((i) => i.entry.pluginId == 'gutenberg');
  expect(other.entry.state, DownloadEntryState.needsAttention);
}
