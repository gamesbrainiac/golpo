import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';

/// Usage: a screen reader announces {'Getting ready to import'}
///
/// The text was announced (spoken through the accessibility channel) since
/// the picker closed.
Future<void> aScreenReaderAnnounces(WidgetTester tester, String text) async {
  expect(bddAnnounced, contains(text));
}
