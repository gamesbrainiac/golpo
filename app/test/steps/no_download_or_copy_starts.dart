import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';

/// Usage: no download or copy starts
Future<void> noDownloadOrCopyStarts(WidgetTester tester) async {
  expect(cardScenario.picker.opened, 1, reason: 'the file was picked');
  expect(cardScenario.gateway.runs, isEmpty);
}
