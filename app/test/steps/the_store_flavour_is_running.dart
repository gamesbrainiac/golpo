import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';

/// Usage: the store flavour is running
///
/// Names the store flavour for the scenario (see "the open flavour is
/// running").
Future<void> theStoreFlavourIsRunning(WidgetTester tester) async {
  aboutFlavour = Flavour.store;
}
