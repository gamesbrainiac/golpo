import 'package:flutter_test/flutter_test.dart';

import '../support/drag_harness.dart';

/// Usage: the folder {'New folder'} has {'Anna, Emma'} in this order
Future<void> theFolderHasInThisOrder(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(await titlesInFolder(param1), param2.split(', '));
}
