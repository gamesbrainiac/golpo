import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: no text is clipped and the transport controls remain reachable
///
/// No layout exception (overflow, clipped text), no two parts overlapping,
/// and every control can be reached and is at least 44 points square.
Future<void> noTextIsClippedAndTheTransportControlsRemainReachable(
  WidgetTester tester,
) async {
  await expectPlayerUsable(tester, 'large text');
  for (final key in [
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
    playerSkipForwardKey,
    playerNextChapterKey,
  ]) {
    await tester.ensureVisible(find.byKey(key));
    expect(find.byKey(key).hitTestable(), findsOneWidget, reason: '$key');
  }
}
