import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_harness.dart';

/// Usage: the book starts playing
Future<void> theBookStartsPlaying(WidgetTester tester) async {
  expect(find.byType(FullScreenPlayer), findsOneWidget);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
