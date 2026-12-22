import 'package:flutter_test/flutter_test.dart';

import '../support/player_text_harness.dart';

/// Usage: a book with a linked text
///
/// The book is loaded and the full-screen player is open on it.
Future<void> aBookWithALinkedText(WidgetTester tester) async {
  playerTextScenario.linked = true;
  await openPlayerWithText(tester);
}
