import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_host_harness.dart';

/// Usage: the plugin host could not start with the reason {'Built-in plugins are not signed for release'}
Future<void> thePluginHostCouldNotStartWithTheReason(
  WidgetTester tester,
  String param1,
) async {
  failPluginHostStart(param1);
}
