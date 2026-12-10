import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a book with {12} chapters
Future<void> aBookWithChapters(WidgetTester tester, num count) async {
  playerScenario.chapterCount = count.toInt();
  await ensureBookLoaded(tester);
}
