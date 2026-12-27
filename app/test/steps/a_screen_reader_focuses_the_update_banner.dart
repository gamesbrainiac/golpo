import 'package:flutter_test/flutter_test.dart';

import '../support/update_ui_harness.dart';

/// Usage: a screen reader focuses the update banner
Future<void> aScreenReaderFocusesTheUpdateBanner(WidgetTester tester) async {
  updateSemantics = tester.ensureSemantics();
  await startUpdateApp(tester);
}
