import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';
import '../support/search_harness.dart';

/// Usage: an iPhone with results for {'dracula'} and the keyboard up
Future<void> anIphoneWithResultsForAndTheKeyboardUp(
  WidgetTester tester,
  String query,
) async {
  await openSearchWithKeyboard(tester, iphone: true);
  await tapSearchField(tester);
  await typeQuery(tester, query);
  expect(keyboardIsUp(tester), isTrue);
  expect(searchRowFinder('Dracula 0'), findsOneWidget);
}
