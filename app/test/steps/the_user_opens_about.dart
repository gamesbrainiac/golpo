import 'package:flutter_test/flutter_test.dart';

import '../support/about_harness.dart';

/// Usage: the user opens About
///
/// Pumps About as the scenario's flavour at the scenario's text size.
Future<void> theUserOpensAbout(WidgetTester tester) =>
    pumpAbout(tester, flavour: aboutFlavour);
