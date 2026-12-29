import 'package:flutter_test/flutter_test.dart';

import '../support/listening_tab_harness.dart';

/// Usage: the book is paused at a place that was not found, and the Text tab is showing
Future<void> theBookIsPausedAtAPlaceThatWasNotFoundAndTheTextTabIsShowing(
  WidgetTester tester,
) async {
  final tab = await openListeningTab(tester);
  await tab.pauseUnheard(tester);
}
