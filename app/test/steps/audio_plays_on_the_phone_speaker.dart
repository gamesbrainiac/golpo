import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: audio plays on the phone speaker
///
/// A book is loaded, so the mini player shows its indicator too.
Future<void> audioPlaysOnThePhoneSpeaker(WidgetTester tester) async {
  testPlayer.routes.route = OutputRoute.phoneSpeaker;
  await ensureBookLoaded(tester);
}
