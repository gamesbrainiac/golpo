import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: it is shown
///
/// The mini player: a book is loaded and the full-screen player closed.
Future<void> itIsShown(WidgetTester tester) async {
  await ensureBookLoaded(tester);
  await tester.pumpAndSettle();
}
