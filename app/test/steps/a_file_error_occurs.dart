import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a file error occurs
///
/// A two-file book whose first file is missing; the next step opens the
/// player on it.
Future<void> aFileErrorOccurs(WidgetTester tester) async {
  playerScenario.fileError = true;
  await ensureBookLoaded(tester);
}
