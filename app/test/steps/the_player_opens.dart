import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

/// Usage: the player opens
Future<void> thePlayerOpens(WidgetTester tester) async {
  expect(find.byType(FullScreenPlayer), findsOneWidget);
}
