import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: a screen reader is on
///
/// Turns the semantics tree on, as a screen reader does.
Future<void> aScreenReaderIsOn(WidgetTester tester) async =>
    ensureScreenReader(tester);
