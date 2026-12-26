import 'package:flutter_test/flutter_test.dart';

import '../support/live_activity_harness.dart';

/// Usage: a download starts
Future<void> aDownloadStarts(WidgetTester tester) async {
  final world = liveActivityWorld;
  final item = world.s.item('Dracula', totalMb: 100, percent: 5);
  world.focus = item;
  await world.setQueue([item], tester);
  await world.setQueue([world.s.moved(item, 20000000)], tester);
}
