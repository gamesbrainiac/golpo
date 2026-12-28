import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: {'Mock Store'} was asked {2} times
Future<void> wasAskedTimes(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  final id = sourceIdOf(param1);
  expect(
    searchScenario.port.calls.where((c) => c.pluginId == id),
    hasLength(param2.toInt()),
  );
}
