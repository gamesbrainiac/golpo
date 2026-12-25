import 'package:flutter_test/flutter_test.dart';

import '../support/chrome_harness.dart';
import '../support/player_ui_harness.dart' show releaseScreenReader;

/// Usage: a polite announcement states {'Chapter 7, The Letter'}
///
/// The announcement channel carries polite announcements only (no assertive
/// flag is sent), and the words are said once.
Future<void> aPoliteAnnouncementStates(
  WidgetTester tester,
  String param1,
) async {
  final said = chromeScenario.open.said;
  expect(said.where((s) => s == param1), hasLength(1), reason: 'said: $said');
  expect(said, hasLength(1), reason: 'nothing else is said');
  releaseScreenReader();
}
