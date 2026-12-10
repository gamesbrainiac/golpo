import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: a {320} by {568} point screen
Future<void> aByPointScreen(WidgetTester tester, num width, num height) async {
  device
    ..landscape = width > height
    ..sizeOverride = Size(width.toDouble(), height.toDouble());
  applyDevice(tester);
}
