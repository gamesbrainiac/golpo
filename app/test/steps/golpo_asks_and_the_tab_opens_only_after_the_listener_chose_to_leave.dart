import 'package:flutter_test/flutter_test.dart';

import '../support/shell_harness.dart';
import '../support/unsaved_input_harness.dart';

/// Usage: Golpo asks, and the tab opens only after the listener chose to leave
Future<void> golpoAsksAndTheTabOpensOnlyAfterTheListenerChoseToLeave(
  WidgetTester tester,
) async {
  await answerUnsaved(tester, leave: false);
  expectTyped(tester, token: typedToken);
  await leaveForDownloads(tester);
  await answerUnsaved(tester, leave: true);
  expect(screenHeading('Downloads'), findsOneWidget);
  await tester.tap(navDestination('Settings'));
  await tester.pumpAndSettle();
  expectTyped(tester);
}
