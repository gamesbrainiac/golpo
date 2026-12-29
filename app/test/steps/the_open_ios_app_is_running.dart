import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';

/// Usage: the open iOS app is running
Future<void> theOpenIosAppIsRunning(WidgetTester tester) async {
  aboutFlavour = Flavour.open;
  aboutPlatform = TargetPlatform.iOS;
}
