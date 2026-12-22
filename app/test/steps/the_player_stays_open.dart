import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

/// Usage: the player stays open
Future<void> thePlayerStaysOpen(WidgetTester tester) async {
  expect(find.byType(FullScreenPlayer), findsOneWidget);
}
