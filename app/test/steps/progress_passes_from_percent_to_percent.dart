import 'package:flutter_test/flutter_test.dart';

import '../support/downloads_harness.dart';
import '../support/search_a11y_harness.dart';

/// Usage: progress passes from {24} percent to {26} percent
///
/// The tab opens at the first figure (the first snapshot is silent), then the
/// queue reports the second, past the throttle.
Future<void> progressPassesFromPercentToPercent(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  recordAnnouncements(tester);
  final s = downloadsScenario;
  await openDownloadsTab(tester);
  await tester.pump();
  await tester.pump();
  expect(searchA11y.said, isEmpty, reason: 'opening the tab is silent');
  final base = s.controller.current.single;
  s.controller.set([s.moved(base, base.totalBytes * param2.toInt() ~/ 100)]);
  s.clock.advance(const Duration(milliseconds: 600));
  await tester.pump();
  await tester.pump();
}
