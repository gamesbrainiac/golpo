import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/text/cover_text_switch.dart';

/// Usage: the text sits beside the controls
///
/// The reader's area is left of the titles and the transport controls, and
/// it is as tall as the pane, not a small square above them.
Future<void> theTextSitsBesideTheControls(WidgetTester tester) async {
  final slot = tester.getRect(find.byKey(playerTextSlotKey));
  for (final key in [
    playerTitleKey,
    playerPlayPauseKey,
    playerSpeedKey,
    playerSleepTimerKey,
  ]) {
    expect(
      slot.right,
      lessThanOrEqualTo(tester.getRect(find.byKey(key)).left),
      reason: '$key is right of the text',
    );
  }
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  expect(slot.right, lessThanOrEqualTo(window.width / 2));
  expect(slot.height, greaterThan(window.height / 2));
}
