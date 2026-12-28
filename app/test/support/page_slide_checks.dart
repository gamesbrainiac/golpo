import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/playback_settings_screen.dart';
import 'package:golpo/shell/sub_page_route.dart';
import 'package:material_ui/material_ui.dart';

/// Opens "Playback" on the Settings tab and stops in the middle of the slide.
Future<void> openPlaybackSettingsHalfway(WidgetTester tester) async {
  final row = find.byKey(playbackSettingsRowKey);
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Drags the open page half off the screen, from the left edge, and holds it.
Future<TestGesture> swipeBackHalfway(WidgetTester tester) async {
  final page = tester.getRect(find.byType(SubPageBackground));
  final gesture = await tester.startGesture(
    page.centerLeft + const Offset(5, 0),
  );
  await gesture.moveBy(const Offset(30, 0));
  await gesture.moveBy(Offset(page.width / 2, 0));
  await tester.pump();
  return gesture;
}

/// Looks at the picture itself: just inside the left edge of the sliding page,
/// where that page draws nothing, every point has its background colour.
Future<void> expectOldPageCovered(WidgetTester tester) async {
  final finder = find.byType(SubPageBackground);
  final page = tester.getRect(finder);
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(page.left, inExclusiveRange(10, window.width - 10));

  final ground = Theme.of(tester.element(finder)).scaffoldBackgroundColor;
  expect(ground.a, 1);

  // The picture is in logical pixels.
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final scale = tester.view.devicePixelRatio;
  final other = await tester.runAsync(() async {
    final image = await layer.toImage(
      Offset.zero & tester.view.physicalSize,
      pixelRatio: 1 / scale,
    );
    final bytes = (await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    ))!;
    final x = page.left.ceil() + 4;
    final wrong = <int>[];
    for (var y = page.top.ceil() + 1; y < page.bottom.floor() - 1; y++) {
      final at = (y * image.width + x) * 4;
      final colour = Color.fromARGB(
        bytes.getUint8(at + 3),
        bytes.getUint8(at),
        bytes.getUint8(at + 1),
        bytes.getUint8(at + 2),
      );
      if (colour.toARGB32() != ground.toARGB32()) wrong.add(y);
    }
    image.dispose();
    return wrong;
  });
  expect(other, isEmpty, reason: 'the old page shows through at these lines');
}
