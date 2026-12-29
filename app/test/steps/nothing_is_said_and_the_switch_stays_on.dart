import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/settings/listening_attempts_text.dart';
import 'package:golpo/features/settings/listening_controller.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/listening_tab_harness.dart';

/// Usage: nothing is said, and the switch stays on
Future<void> nothingIsSaidAndTheSwitchStaysOn(WidgetTester tester) async {
  final tab = listeningTab;
  expect(tab.seen, isEmpty);
  expect(tab.follow.rig.said, isEmpty);
  expect(tab.follow.container.read(listeningEnabledProvider), isTrue);
  expect(tab.recogniser.supportNow, SpeechSupport.ready);
  expect(
    attemptLines(tab.attempts.first).first,
    'Reason: an app began to record, so the recognition was stopped',
  );
}
