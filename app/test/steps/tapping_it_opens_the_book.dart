import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/outcome_notification_harness.dart';
import '../support/player_harness.dart';

/// Usage: tapping it opens the book
Future<void> tappingItOpensTheBook(WidgetTester tester) async {
  await tapOutcomeBody(tester, shownFinishedNotification!);
  expect(find.byType(FullScreenPlayer), findsOneWidget);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
