import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import '../support/device_fixtures.dart';
import '../support/player_ui_harness.dart';

/// Usage: a phone {360} points wide at {200}% text with a book loaded
Future<void> aPhonePointsWideAtTextWithABookLoaded(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  useDevice(
    tester,
    phone,
    size: Size(param1.toDouble(), 640),
    textScale: param2 / 100,
  );
  await ensureBookLoaded(tester);
}
