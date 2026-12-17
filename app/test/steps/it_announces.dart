import 'package:flutter_test/flutter_test.dart';

import '../support/import_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: it announces {'Playing on headphones'}
///
/// The screen reader was sent exactly that announcement.
Future<void> itAnnounces(WidgetTester tester, String param1) async {
  expect(bddAnnounced, contains(param1));
  releaseScreenReader();
}
