import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/play_on_picker.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';

/// Usage: the picker opens without covering the transport controls beyond its panel and playback continues
///
/// The picker is a side panel left of the controls column: it does not
/// overlap the transport controls, fits the window height, and the engine
/// is still sounding.
Future<void>
thePickerOpensWithoutCoveringTheTransportControlsBeyondItsPanelAndPlaybackContinues(
  WidgetTester tester,
) async {
  expect(find.text('Play on'), findsOneWidget);
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final panel = tester.getRect(find.byKey(playOnPanelKey));
  expect(panel.height, lessThanOrEqualTo(window.height));
  expect(panel.right, lessThanOrEqualTo(window.width / 2));
  for (final key in [
    playerPreviousChapterKey,
    playerSkipBackKey,
    playerPlayPauseKey,
  ]) {
    final control = tester.getRect(find.byKey(key));
    expect(panel.overlaps(control), isFalse, reason: '$key');
  }
  expect(testPlayer.backend.status.isSounding, isTrue);
}
