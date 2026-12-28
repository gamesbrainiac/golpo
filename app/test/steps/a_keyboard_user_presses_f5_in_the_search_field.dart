import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_harness.dart';

/// Usage: a keyboard user presses F5 in the search field
Future<void> aKeyboardUserPressesF5InTheSearchField(WidgetTester tester) async {
  await tester.tap(find.byKey(searchFieldKey));
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.f5);
  await settleSearch(tester);
}
