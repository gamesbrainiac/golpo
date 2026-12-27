import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Apple refuses an upload whose code uses one of its listed functions without
/// a declared reason, so the manifest must exist and be part of the app.
void main() {
  test('the iPhone app ships its privacy manifest with every reason', () {
    final manifest = File('ios/Runner/PrivacyInfo.xcprivacy')
        .readAsStringSync();
    for (final expected in [
      'NSPrivacyAccessedAPICategoryDiskSpace',
      'E174.1',
      'NSPrivacyAccessedAPICategoryFileTimestamp',
      'C617.1',
      '3B52.1',
      'NSPrivacyAccessedAPICategoryUserDefaults',
      'CA92.1',
    ]) {
      expect(manifest, contains('<string>$expected</string>'));
    }

    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    expect(project, contains('PrivacyInfo.xcprivacy in Resources */,'));
  });
}
