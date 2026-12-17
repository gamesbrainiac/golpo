import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

import '../support/play_on_harness.dart';

/// Usage: names wrap without clipping and each row is at least {44} points tall
///
/// No overflow was reported, the long name takes more than one line and lies
/// inside its row, and every row is at least [minPoints] tall (on Android at
/// least 48 dp, which is larger and also met).
Future<void> namesWrapWithoutClippingAndEachRowIsAtLeastPointsTall(
  WidgetTester tester,
  num minPoints,
) async {
  expect(tester.takeException(), isNull);
  expect(find.text(longOutputName), findsOneWidget);
  final scale = tester.platformDispatcher.textScaleFactor;
  expect(scale, 2);
  final name = tester.getRect(find.text(longOutputName));
  final oneLine =
      (tester.widget<Text>(find.text(longOutputName)).style?.fontSize ?? 16) *
      scale;
  expect(name.height, greaterThan(oneLine * 1.5), reason: 'name wraps');
  final long = tester.getRect(rowNamed(longOutputName));
  expect(name.left, greaterThanOrEqualTo(long.left));
  expect(name.right, lessThanOrEqualTo(long.right));
  expect(name.top, greaterThanOrEqualTo(long.top));
  expect(name.bottom, lessThanOrEqualTo(long.bottom));
  for (final id in ['This phone', longOutputName]) {
    final height = tester.getSize(rowNamed(id)).height;
    expect(height, greaterThanOrEqualTo(minPoints), reason: id);
    expect(
      height,
      greaterThanOrEqualTo(playOnTargetSize(tester.element(rowNamed(id)))),
      reason: '$id (platform minimum)',
    );
  }
}
