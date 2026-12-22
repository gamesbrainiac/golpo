import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/full_screen_player.dart';

import '../support/player_text_harness.dart';

/// Usage: the reader replaces the cover
Future<void> theReaderReplacesTheCover(WidgetTester tester) async {
  expect(readerShowing, isTrue);
  expect(find.byKey(playerCoverKey), findsNothing);
}
