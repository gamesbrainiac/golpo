import 'package:flutter_test/flutter_test.dart';

import '../support/keyboard_harness.dart';

/// Usage: a screen reader user activates {'Done, close the keyboard'}
Future<void> aScreenReaderUserActivates(WidgetTester tester, String label) =>
    screenReaderActivates(tester, label);
