import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';

/// Usage: no marker is drawn and the {'Estimated position'} indicator is shown as off
Future<void> noMarkerIsDrawnAndTheIndicatorIsShownAsOff(
  WidgetTester tester,
  String param1,
) async {
  final f = followScenario;
  expect(f.markerRect(tester), isNull);
  expect(f.indicatorText(tester), startsWith(param1));
  expect(f.indicatorText(tester), endsWith(', off'));
}
