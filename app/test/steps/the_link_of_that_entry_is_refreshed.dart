import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/downloads_harness.dart';
import '../support/preparing_world.dart';

/// Usage: the link of that entry is refreshed
///
/// The refresh meets the scripted `getDownload` failure. The core's own
/// outcome for `auth-required` of a plugin without an account (the
/// [RefreshAttention] of task 2.3, tested there) is what the entry then
/// holds: this step hands the Downloads tab exactly that entry.
Future<void> theLinkOfThatEntryIsRefreshed(WidgetTester tester) async {
  final s = downloadsScenario;
  final failed = await preparingWorld.descriptors.fetch(
    const PluginTitle(
      pluginId: 'librivox',
      pluginName: 'LibriVox',
      sourceId: 'i',
    ),
    CancelToken(),
  );
  expect(failed, isA<StartDescriptorFailed>());
  const attention = RefreshAttention.settingsAuth;
  final before = s.controller.current.single;
  s.controller.set([
    s.item(
      'Dracula',
      state: DownloadEntryState.needsAttention,
      reason: attention.code,
      fix: attention.fix,
      pluginId: before.entry.pluginId,
    ),
  ]);
  await tester.pump();
  await tester.pump();
}
