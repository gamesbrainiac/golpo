import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the user opens the full-screen player
Future<void> theUserOpensTheFullscreenPlayer(WidgetTester tester) =>
    ensurePlayerOpen(tester);
