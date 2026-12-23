import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/player_text_layout_harness.dart';

/// Usage: the device rotates to landscape
///
/// The window turns on its side: its width and height swap.
Future<void> theDeviceRotatesToLandscape(WidgetTester tester) async {
  final now = device.size;
  await resizeWindow(tester, Size(now.height, now.width));
}
