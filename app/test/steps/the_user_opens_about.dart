import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: the user opens About
///
/// Pumps About as the scenario's flavour and platform at the scenario's text
/// size.
Future<void> theUserOpensAbout(WidgetTester tester) =>
    pumpScenarioAbout(tester);
