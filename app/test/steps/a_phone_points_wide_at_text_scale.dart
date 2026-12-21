import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';

/// Usage: a phone {320} points wide at {200}% text scale
Future<void> aPhonePointsWideAtTextScale(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  useDevice(
    tester,
    phone,
    textScale: param2 / 100,
    size: Size(param1.toDouble(), 640),
  );
}
