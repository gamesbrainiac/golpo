import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_screen.dart';

import '../support/search_harness.dart';

/// Usage: the user types {'dracula'} and stops for {1000} ms
Future<void> theUserTypesAndStopsForMs(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  await tester.enterText(find.byKey(searchFieldKey), param1);
  await tester.pump();
  searchScenario.clock.advance(Duration(milliseconds: param2.toInt()));
  await settleSearch(tester);
}
