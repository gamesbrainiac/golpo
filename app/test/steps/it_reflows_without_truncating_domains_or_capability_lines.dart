import 'package:flutter_test/flutter_test.dart';

import '../support/plugin_ui_harness.dart';

/// Usage: it reflows without truncating domains or capability lines
Future<void> itReflowsWithoutTruncatingDomainsOrCapabilityLines(
  WidgetTester tester,
) async {
  await consentReflows(tester);
}
