import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/player_harness.dart';

/// Usage: the player closes and audio continues
Future<void> thePlayerClosesAndAudioContinues(WidgetTester tester) async {
  expect(find.byKey(playerCoverKey), findsNothing);
  expect(find.byKey(miniPlayerKey), findsOneWidget);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
