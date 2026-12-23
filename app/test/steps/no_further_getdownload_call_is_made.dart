import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: no further getDownload call is made
///
/// Ten minutes pass on the scenario clock after Cancel.
Future<void> noFurtherGetdownloadCallIsMade(WidgetTester tester) async {
  final world = preparingWorld;
  await passTime(
    tester,
    const Duration(minutes: 10),
    step: const Duration(seconds: 30),
  );
  expect(world.descriptors.calls, world.callsAtTap);
}
