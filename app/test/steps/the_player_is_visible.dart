import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the player is visible
Future<void> thePlayerIsVisible(WidgetTester tester) =>
    ensurePlayerOpen(tester);
