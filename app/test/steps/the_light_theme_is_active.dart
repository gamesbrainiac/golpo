import 'package:flutter/widgets.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';

/// Usage: the light theme is active
Future<void> theLightThemeIsActive(WidgetTester tester) async {
  // The theme setting is "System" by default: the platform brightness decides.
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
}
