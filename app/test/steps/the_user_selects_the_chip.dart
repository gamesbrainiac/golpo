import 'package:flutter_test/flutter_test.dart';

import '../support/search_harness.dart';

/// Usage: the user selects the chip {'Mock Store'}
Future<void> theUserSelectsTheChip(WidgetTester tester, String param1) =>
    tapChip(tester, param1);
