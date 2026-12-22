import 'dart:ui' show Brightness;

import 'package:flutter_test/flutter_test.dart';

/// Usage: the app switches from dark to light
Future<void> theAppSwitchesFromDarkToLight(WidgetTester tester) async {
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
  await tester.pumpAndSettle();
}
