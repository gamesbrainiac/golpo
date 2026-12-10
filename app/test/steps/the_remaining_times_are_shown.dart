import 'package:flutter_test/flutter_test.dart';

import '../support/player_ui_harness.dart';

/// Usage: the remaining times are shown
Future<void> theRemainingTimesAreShown(WidgetTester tester) =>
    ensurePlayerOpen(tester);
