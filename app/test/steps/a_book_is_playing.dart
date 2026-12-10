import 'package:flutter_test/flutter_test.dart';

import '../support/player_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a book is playing
Future<void> aBookIsPlaying(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  expect(testPlayer.backend.status.isSounding, isTrue);
}
