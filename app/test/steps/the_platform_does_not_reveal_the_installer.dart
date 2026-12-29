import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';

/// Usage: the platform does not reveal the installer
Future<void> thePlatformDoesNotRevealTheInstaller(WidgetTester tester) async {
  aboutFlavour = Flavour.open;
  aboutPlatform = TargetPlatform.android;
  aboutInstallerPackage = null;
}
