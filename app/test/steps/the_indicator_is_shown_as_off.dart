import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: the {'Estimated position'} indicator is shown as off
Future<void> theIndicatorIsShownAsOff(
  WidgetTester tester,
  String param1,
) async {
  final f = followScenario;
  expect(f.markerBlock(tester), isNull, reason: 'the estimate is out of view');
  expect(f.indicatorText(tester), startsWith(param1));
  expect(f.indicatorText(tester), endsWith(', off'));
}
