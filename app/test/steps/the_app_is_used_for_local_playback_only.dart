import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the app is used for local playback only
///
/// The app comes up and a book plays on the phone; the picker stays closed.
Future<void> theAppIsUsedForLocalPlaybackOnly(WidgetTester tester) async {
  await ensurePlayerOpen(tester);
  await tester.pumpAndSettle();
}
