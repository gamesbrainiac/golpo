import 'package:flutter_test/flutter_test.dart';

import '../support/secret_settings_harness.dart';

/// Usage: the next plugin call reads the key with host.settings.secret {'torboxApiKey'}
Future<void> theNextPluginCallReadsTheKeyWithHostsettingssecret(
  WidgetTester tester,
  String param1,
) async {
  // `host.settings.secret(key)` reads the host's secret store.
  expect(await storedSecret('LibriVox', param1), sentinelKey);
}
