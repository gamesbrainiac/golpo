import 'package:flutter_test/flutter_test.dart';

import '../support/candidate_harness.dart';

/// Usage: every plugin that declares metadata is disabled
Future<void> everyPluginThatDeclaresMetadataIsDisabled(
  WidgetTester tester,
) async {
  fakeDetails.metadataEnabled = false;
}
