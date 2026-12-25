import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/play_on_harness.dart';

/// Usage: a phone in landscape at {200}% text scale
Future<void> aPhoneInLandscapeAtTextScale(
  WidgetTester tester,
  num param1,
) async {
  device.textScale = param1 / 100;
  device.cutout = true;
  holdPhoneInLandscape(tester);
}
