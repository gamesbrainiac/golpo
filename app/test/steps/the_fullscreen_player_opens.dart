import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

/// Usage: the full-screen player opens
Future<void> theFullscreenPlayerOpens(WidgetTester tester) async {
  expect(find.byKey(playerCoverKey), findsOneWidget);
  expect(find.byKey(playerCloseKey), findsOneWidget);
}
