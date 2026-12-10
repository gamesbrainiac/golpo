import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/mini_player.dart';

import '../support/player_ui_harness.dart';
import '../support/shell_harness.dart';

/// Usage: no book is loaded
Future<void> noBookIsLoaded(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  expect(playerScenario.loaded, isFalse);
  expect(find.byKey(miniPlayerKey), findsNothing);
}
