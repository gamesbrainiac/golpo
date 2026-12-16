import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: the mini player is too narrow for the icon beside its controls
///
/// A 300 point wide window: under the mini player's Output icon threshold.
Future<void> theMiniPlayerIsTooNarrowForTheIconBesideItsControls(
  WidgetTester tester,
) async {
  useDevice(tester, phone, size: const Size(300, 640));
}
