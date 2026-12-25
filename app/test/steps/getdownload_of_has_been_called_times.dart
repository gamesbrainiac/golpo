import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: getDownload of {'LibriVox'} has been called {2} times
Future<void> getdownloadOfHasBeenCalledTimes(
  WidgetTester tester,
  String param1,
  num param2,
) async {
  expect(preparingWorld.descriptors.calls, param2);
}
