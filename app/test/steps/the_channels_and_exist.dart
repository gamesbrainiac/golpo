import 'package:flutter_test/flutter_test.dart';

import '../support/notification_harness.dart';

/// Usage: the channels {'Download progress'}, {'Download finished'} and {'Needs attention'} exist
Future<void> theChannelsAndExist(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final names = testNotifier.channels.map((c) => c.name).toList();
  expect(names, unorderedEquals([param1, param2, param3]));
}
