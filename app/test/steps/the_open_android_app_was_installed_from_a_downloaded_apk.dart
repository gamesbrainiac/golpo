import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/flavour/flavour.dart';

import '../support/about_harness.dart';

/// Usage: the open Android app was installed from a downloaded APK
///
/// An APK opened from a download is installed by the system package
/// installer, which the platform names.
Future<void> theOpenAndroidAppWasInstalledFromADownloadedApk(
  WidgetTester tester,
) async {
  aboutFlavour = Flavour.open;
  aboutPlatform = TargetPlatform.android;
  aboutInstallerPackage = 'com.google.android.packageinstaller';
}
