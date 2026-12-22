import 'package:flutter_test/flutter_test.dart';

import '../support/companion_card_harness.dart';
import '../support/read_card_harness.dart';
import '../support/search_harness.dart';
import '../support/shell_harness.dart';

/// Usage: the user taps {'Sign in to search Mock Store'}
///
/// Taps the first control showing that text. In a Companion text card
/// scenario that has seeded its book but not opened the screen yet, the screen
/// opens first (the Read scenarios).
Future<void> theUserTaps(WidgetTester tester, String param1) async {
  if (!golpoAppPumped && cardScenario.book != null) {
    await ensureReadScreen(tester);
  }
  final target = find.text(param1).first;
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await settleSearch(tester);
}
