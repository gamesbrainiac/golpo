import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the section of {'Mock Store'} arrives with {20} results
Future<void> theSectionOfArrivesWithResults(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final id = sourceIdOf(param1);
  searchScenario.release(id, pageOf(param2.toInt(), id));
  await settleSearch(tester);
}
