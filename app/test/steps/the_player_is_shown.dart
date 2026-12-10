import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the player is shown
Future<void> thePlayerIsShown(WidgetTester tester) => ensurePlayerOpen(tester);
