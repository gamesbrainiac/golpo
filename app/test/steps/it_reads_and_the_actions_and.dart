import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';
import '../support/sleep_countdown_harness.dart';

/// Usage: it reads {'Sleep timer, 4 minutes left'} and the actions {'Add 10 minutes'} and {'Turn off sleep timer'}
///
/// What a screen reader says for the countdown notification: its title and
/// body as one phrase, then the labels of its two buttons in order.
Future<void> itReadsAndTheActionsAnd(
  WidgetTester tester,
  String param1,
  String param2,
  String param3,
) async {
  final note = countdownNotification();
  expect(note, isNotNull, reason: 'no countdown notification is shown');
  expect('${note!.title}, ${note.body}', param1);
  expect([for (final a in note.actions) a.label], [param2, param3]);
  releaseScreenReader();
}
