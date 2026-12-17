import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';

/// Usage: the list scrolls and the volume control stays visible
///
/// The rows' list can be scrolled (more content than room), the volume
/// slider is inside the window, and scrolling the list does not move it.
Future<void> theListScrollsAndTheVolumeControlStaysVisible(
  WidgetTester tester,
) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final scrollable = find.descendant(
    of: find.byKey(playOnListKey),
    matching: find.byType(Scrollable),
  );
  final position = tester.state<ScrollableState>(scrollable).position;
  expect(position.maxScrollExtent, greaterThan(0), reason: 'list scrolls');
  final before = tester.getRect(find.byKey(playOnVolumeKey));
  expect(before.top, greaterThanOrEqualTo(0));
  expect(before.bottom, lessThanOrEqualTo(window.height));
  await tester.drag(find.byKey(playOnListKey), const Offset(0, -150));
  await tester.pumpAndSettle();
  expect(position.pixels, greaterThan(0), reason: 'list moved');
  expect(tester.getRect(find.byKey(playOnVolumeKey)), before);
}
