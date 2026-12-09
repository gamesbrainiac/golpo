import 'package:flutter_test/flutter_test.dart';

import '../support/shell_checks.dart';

/// Usage: no shell content or control is obscured by the cutout or the system gesture area
///
/// The cutout and the gesture bar are the insets of the device fixture; the
/// destination targets, every text and every button must lie inside the window
/// minus those insets.
Future<void> noShellContentOrControlIsObscuredByTheCutoutOrTheSystemGestureArea(
  WidgetTester tester,
) async {
  expectNothingUnderInsets(tester);
}
