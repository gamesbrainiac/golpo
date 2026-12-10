import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/player_ui_harness.dart';

/// Usage: the mini player is visible
Future<void> theMiniPlayerIsVisible(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  expect(find.byKey(miniPlayerKey), findsOneWidget);
}
