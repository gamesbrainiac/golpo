import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/secret_settings_harness.dart';

/// Usage: an update that no longer declares {'premiumizeApiKey'} is installed
Future<void> anUpdateThatNoLongerDeclaresIsInstalled(
  WidgetTester tester,
  String param1,
) async {
  final world = await wipeWorldOf(tester, 'LibriVox');
  final kept = declaredSecrets('LibriVox')..remove(param1);
  // The host's own install path, which runs the update hooks.
  final outcome = await tester.runAsync(
    () => world.install(kept, version: '1.1.0'),
  );
  expect(outcome, isA<Updated>());
}
