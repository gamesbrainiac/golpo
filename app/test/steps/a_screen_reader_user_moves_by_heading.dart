import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a screen reader user moves by heading
Future<void> aScreenReaderUserMovesByHeading(WidgetTester tester) async {
  ensureScreenReader(tester);
  await tester.pump();
}
