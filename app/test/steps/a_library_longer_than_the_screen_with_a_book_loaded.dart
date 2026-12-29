import 'package:flutter_test/flutter_test.dart';

import '../support/library_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: a library longer than the screen with a book loaded
Future<void> aLibraryLongerThanTheScreenWithABookLoaded(
  WidgetTester tester,
) async {
  await ensureBookLoaded(tester);
  await testLibrary.addBooks(30);
  await tester.pumpAndSettle();
}
