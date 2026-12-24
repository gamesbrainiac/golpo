import 'package:flutter_test/flutter_test.dart';

import '../support/sleep_countdown_harness.dart';

/// Usage: the screen is locked
///
/// Locking the screen sends the app to the background (inactive, hidden,
/// paused), as Android reports it.
Future<void> theScreenIsLocked(WidgetTester tester) async {
  await sendAppToBackground(tester);
}
