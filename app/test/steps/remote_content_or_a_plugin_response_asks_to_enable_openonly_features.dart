import 'package:flutter_test/flutter_test.dart';

import '../support/remote_flavour_inputs.dart';

/// Usage: remote content or a plugin response asks to enable open-only features
///
/// Feeds the app's own pieces every flavour claim a remote party could send: a
/// plugin's answer and storage, an imported backup, flavour-like stored
/// preferences and the callback address the plugin reads
/// (`feedRemoteInputs`). The build itself is the one this test process was
/// compiled as; `tools/test.sh` also runs `test/flavour/nothing_remote_test.dart`
/// with the store defines.
Future<void> remoteContentOrAPluginResponseAsksToEnableOpenonlyFeatures(
  WidgetTester tester,
) async {
  addTearDown(() => remoteRunOfScenario = null);
  remoteRunOfScenario = await tester.runAsync(feedRemoteInputs);
}
