import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

/// Usage: the transport controls remain visible
///
/// Previous chapter, back, play, forward and next chapter are on screen
/// (inside the window, never behind the text) and can be tapped.
Future<void> theTransportControlsRemainVisible(WidgetTester tester) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  for (final key in [
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
    playerSkipForwardKey,
    playerNextChapterKey,
  ]) {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump();
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
    final r = tester.getRect(find.byKey(key));
    expect(r.top, greaterThanOrEqualTo(0), reason: '$key');
    expect(r.bottom, lessThanOrEqualTo(window.height), reason: '$key');
    expect(r.left, greaterThanOrEqualTo(0), reason: '$key');
    expect(r.right, lessThanOrEqualTo(window.width), reason: '$key');
  }
  expect(tester.takeException(), isNull);
}
