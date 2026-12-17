import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/import_harness.dart';
import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a screen reader is on and audio plays on the speaker
Future<void> aScreenReaderIsOnAndAudioPlaysOnTheSpeaker(
  WidgetTester tester,
) async {
  ensureScreenReader(tester);
  bddAnnounced = captureAnnouncements(tester);
  await ensureBookLoaded(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
  expect(testPlayer.routes.route, OutputRoute.phoneSpeaker);
}
