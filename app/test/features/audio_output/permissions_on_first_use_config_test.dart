@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the app asks for in the native project files (task 7.13): iOS has no
/// Cast, so no Bonjour entry, and its local network text is not about audio
/// (`no_cast_on_ios_test.dart` holds what it is about); Android names the
/// two Nearby devices permissions and nothing else for audio output. Asked
/// only on first use is proved by `nearby_devices_permission_test.dart`.
void main() {
  final plist = File('ios/Runner/Info.plist').readAsStringSync();
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  group('iOS Info.plist', () {
    test(
      'asks for no local network for audio, and has no Bonjour services',
      () {
        expect(plist, contains('UIBackgroundModes'), reason: 'the right file');
        expect(
          RegExp(
            r'<key>NSLocalNetworkUsageDescription</key>\s*<string>.*(speaker|audio|cast)',
            caseSensitive: false,
          ).hasMatch(plist),
          isFalse,
        );
        expect(plist, isNot(contains('NSBonjourServices')));
        expect(plist.toLowerCase(), isNot(contains('googlecast')));
      },
    );

    test('keeps audio playing in the background, for AirPlay too', () {
      final modes = RegExp(
        r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist);
      expect(modes, isNotNull);
      expect(modes!.group(1), contains('<string>audio</string>'));
    });
  });

  group('AndroidManifest.xml', () {
    test(
      'asks for Nearby devices as a runtime permission, not for location',
      () {
        expect(manifest, contains('android.permission.BLUETOOTH_CONNECT'));
        expect(
          RegExp(
            r'android\.permission\.BLUETOOTH_SCAN"\s+'
            r'android:usesPermissionFlags="neverForLocation"',
          ).hasMatch(manifest),
          isTrue,
        );
        for (final other in [
          'ACCESS_FINE_LOCATION',
          'ACCESS_COARSE_LOCATION',
          'NEARBY_WIFI_DEVICES',
          'CHANGE_WIFI_MULTICAST_STATE',
          'BLUETOOTH_ADVERTISE',
          'BLUETOOTH_ADMIN',
        ]) {
          expect(manifest, isNot(contains('android.permission.$other')));
        }
      },
    );
  });
}
