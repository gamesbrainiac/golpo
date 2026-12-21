import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the section of {'Mock Store'} arrives
Future<void> theSectionOfArrives(WidgetTester tester, String param1) async {
  final id = sourceIdOf(param1);
  searchScenario.release(id, pageOf(20, id));
  await settleSearch(tester);
}
