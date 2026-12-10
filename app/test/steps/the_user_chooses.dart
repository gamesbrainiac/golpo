import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user chooses {'Export library data'}
///
/// Taps the visible control with that text.
Future<void> theUserChooses(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await settlePlayer(tester);
}
