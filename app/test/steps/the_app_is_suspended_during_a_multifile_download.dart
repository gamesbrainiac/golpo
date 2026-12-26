import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: the app is suspended during a multi-file download
///
/// A book of ten files with the first three complete, shown in the
/// activity; then the app leaves the foreground.
Future<void> theAppIsSuspendedDuringAMultifileDownload(
  WidgetTester tester,
) async {
  final world = liveActivityWorld;
  final item = world.s.item(
    'Twelve Files',
    totalMb: 100,
    bytesDone: 30000000,
    filesDone: 3,
  );
  world.focus = item;
  await world.setQueue([item], tester);
  expect(world.platform.showing, isTrue);
  world.bridge.backgrounded();
}
