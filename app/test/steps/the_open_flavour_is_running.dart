import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';

/// Usage: the open flavour is running
///
/// Names the open flavour for the scenario (the flavour is a compile-time
/// constant, so widgets under test take it as a parameter).
Future<void> theOpenFlavourIsRunning(WidgetTester tester) async {
  aboutFlavour = Flavour.open;
}
