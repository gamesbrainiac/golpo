// Tests at large text with the app's own fonts and Android's own scaling.
//
// Most of the suite draws text in the stand-in test font (square glyphs, a
// line exactly as high as its size) and scales it linearly. The app draws
// Inter and Sora, whose lines are about 20% taller, and on Android 14 and
// later a font size of 2.0 scales small text by 2.0 but large sizes by much
// less (a 76 point row grows to about 79, not 152). A layout that sizes a box
// from `textScaler.scale(rowHeight)` passes the first and overflows on the
// device (LIB-321). Tests that must see what the device sees use this file.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../theme/font_loader.dart';
import 'landscape_harness.dart';
import 'shell_harness.dart';

/// Loads the bundled Inter, Sora and icon fonts once per test process.
/// Call it from `setUpAll`.
Future<void> useRealFonts() => ensureGolpoFonts();

/// The window shapes of the large-text matrix.
const realFontWindows = <(String, Size)>[
  ('tablet landscape 1280x800', Size(1280, 800)),
  ('tablet portrait 800x1280', Size(800, 1280)),
  ('phone portrait 360x640', Size(360, 640)),
  ('phone landscape 800x360', Size(800, 360)),
];

/// The Android font sizes of the matrix: default, "large" and the largest.
const realFontScales = <double>[1.0, 1.3, 2.0];

/// Android's non-linear font scaling (API 34+), approximated.
///
/// Sizes up to 12 scale by the full [fontScale]; sizes grow less the larger
/// they are, and 100 and above do not scale at all. Between 12 and 100 the
/// scaled size is interpolated in a straight line, which matches the
/// platform's table within a point or two for the sizes the app uses.
class AndroidTextScaler extends TextScaler {
  const AndroidTextScaler(this.fontScale);

  final double fontScale;

  @override
  double scale(double fontSize) {
    if (fontScale == 1.0) return fontSize;
    if (fontSize <= 12) return fontSize * fontScale;
    if (fontSize >= 100) return fontSize;
    final from = 12 * fontScale;
    return from + (fontSize - 12) / 88 * (100 - from);
  }

  @override
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is AndroidTextScaler && other.fontScale == fontScale;

  @override
  int get hashCode => fontScale.hashCode;

  @override
  String toString() => 'AndroidTextScaler($fontScale)';
}

/// Makes the app of this test see [AndroidTextScaler] and nothing else
/// change (`pumpGolpoApp` and every harness built on it put it around the app).
void useAndroidTextScale(double fontScale) => wrapAppForThisTest(
  (child) => Builder(
    builder: (context) => MediaQuery(
      data: MediaQueryData.fromView(View.of(context))
          .copyWith(textScaler: AndroidTextScaler(fontScale)),
      child: child,
    ),
  ),
);

/// Runs [body] with what the framework reports (an overflow is one) collected
/// into the list it is given, then expects the list to be empty. The test
/// binding installs its own error handler when a test starts, so this must be
/// called from inside the test body.
Future<void> expectNoFrameworkErrors(
  Future<void> Function(List<String> problems) body,
) async {
  final problems = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) =>
      problems.add(details.exceptionAsString().split('\n').first);
  try {
    await body(problems);
  } finally {
    FlutterError.onError = previous;
  }
  expect(problems, isEmpty);
}

/// Puts a [size] window with dark or light [brightness] on the test view and
/// Android's text scaling at [scale] under the app.
void useRealFontWindow(
  WidgetTester tester,
  Size size,
  double scale,
  Brightness brightness,
) {
  setWindow(tester, size, scale: scale);
  useAndroidTextScale(scale);
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
}
