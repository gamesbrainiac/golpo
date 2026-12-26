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

/// Android's non-linear font scaling (API 34 and later), as the platform does
/// it: `FontScaleConverterFactory` and `FontScaleConverterImpl` in AOSP
/// (frameworks/base/core/java/android/content/res/, main branch, read
/// 2026-12-26). A font scale from 1.05 up has a table that maps the sizes
/// 8, 10, 12, 14, 18, 20, 24, 30 and 100 to what they become; sizes between
/// are interpolated in a straight line, sizes below 8 are scaled by the ratio
/// of the first pair (a line from zero), sizes above 100 by the ratio of the
/// last. A scale between two tables uses a table interpolated between them;
/// one above 2.0 or below 1.05 is linear.
class AndroidTextScaler extends TextScaler {
  const AndroidTextScaler(this.fontScale);

  final double fontScale;

  static const _fromSp = [8.0, 10.0, 12.0, 14.0, 18.0, 20.0, 24.0, 30.0, 100.0];

  /// The `toDp` rows of the platform's tables, by font scale.
  static const _tables = <(double, List<double>)>[
    (1.05, [8.4, 10.5, 12.6, 14.8, 18.6, 20.6, 24.4, 30, 100]),
    (1.1, [8.8, 11, 13.2, 15.6, 19.2, 21.2, 24.8, 30, 100]),
    (1.15, [9.2, 11.5, 13.8, 16.4, 19.8, 21.8, 25.2, 30, 100]),
    (1.2, [9.6, 12, 14.4, 17.2, 20.4, 22.4, 25.6, 30, 100]),
    (1.3, [10.4, 13, 15.6, 18.8, 21.6, 23.6, 26.4, 30, 100]),
    (1.5, [12, 15, 18, 22, 24, 26, 28, 30, 100]),
    (1.8, [14.4, 18, 21.6, 24.4, 27.6, 30.8, 32.8, 34.8, 100]),
    (2.0, [16, 20, 24, 26, 30, 34, 36, 38, 100]),
  ];

  List<double>? get _row {
    if (fontScale < 1.05 - 0.01 || fontScale > 2.0) return null;
    for (var i = 0; i < _tables.length; i++) {
      final (key, row) = _tables[i];
      if (key == fontScale) return row;
      if (key > fontScale) {
        final (lowerKey, lower) = _tables[i - 1];
        final t = (fontScale - lowerKey) / (key - lowerKey);
        return [
          for (var j = 0; j < _fromSp.length; j++)
            lower[j] + (row[j] - lower[j]) * t,
        ];
      }
    }
    return null;
  }

  @override
  double scale(double fontSize) {
    final row = _row;
    if (row == null) return fontSize * fontScale;
    if (fontSize <= 0) return fontSize;
    if (fontSize >= _fromSp.last) return fontSize * row.last / _fromSp.last;
    var i = 0;
    while (i < _fromSp.length - 1 && fontSize >= _fromSp[i + 1]) {
      i++;
    }
    final startSp = fontSize < _fromSp.first ? 0.0 : _fromSp[i];
    final startDp = fontSize < _fromSp.first ? 0.0 : row[i];
    final endSp = fontSize < _fromSp.first ? _fromSp.first : _fromSp[i + 1];
    final endDp = fontSize < _fromSp.first ? row.first : row[i + 1];
    return startDp +
        (fontSize - startSp) / (endSp - startSp) * (endDp - startDp);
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
