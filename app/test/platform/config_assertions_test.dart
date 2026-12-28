// Source-tree assertions for the background-audio platform configuration
// (PLY-202). They read the checked-in manifest, plist, Gradle and Xcode files,
// so they run on the host with no device. See docs/platform-config.md.
//
// The iOS audio session category (`playback`) is set from Dart by a later
// task through audio_session; nothing native sets it, so nothing here checks
// it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart'
    show addBookmarkIcon, bookmarkAddedIcon;

String _read(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('Expected $path (tests run from app/; run `cd app && flutter test`).');
  }
  return file.readAsStringSync();
}

/// The opening tag of the first element named [tag] that contains [marker],
/// or null when there is none.
String? _element(String xml, String tag, String marker) {
  for (final m in RegExp('<$tag\\b[^>]*>', dotAll: true).allMatches(xml)) {
    if (m.group(0)!.contains(marker)) return m.group(0);
  }
  return null;
}

void main() {
  final manifest = _read('android/app/src/main/AndroidManifest.xml');
  final plist = _read('ios/Runner/Info.plist');
  final gradle = _read('android/app/build.gradle.kts');
  final pbxproj = _read('ios/Runner.xcodeproj/project.pbxproj');

  final permissions = RegExp(r'<uses-permission\s+android:name="([^"]+)"')
      .allMatches(manifest)
      .map((m) => m.group(1)!)
      .toList();

  group('Android manifest', () {
    for (final name in const [
      'FOREGROUND_SERVICE',
      'FOREGROUND_SERVICE_MEDIA_PLAYBACK',
      'WAKE_LOCK',
      'POST_NOTIFICATIONS',
      // For on-device speech recognition of the book's own file only (owner's
      // yes of 2026-12-28); listening_privacy_test.dart holds its rules.
      'RECORD_AUDIO',
    ]) {
      test('declares $name exactly once', () {
        final count = permissions
            .where((p) => p == 'android.permission.$name')
            .length;
        expect(
          count,
          1,
          reason:
              'AndroidManifest.xml must contain exactly one '
              '<uses-permission android:name="android.permission.$name"/>; '
              'found $count. Add or deduplicate it.',
        );
      });
    }

    test('declares no forbidden permission', () {
      const forbidden = [
        'READ_EXTERNAL_STORAGE',
        'WRITE_EXTERNAL_STORAGE',
        'MANAGE_EXTERNAL_STORAGE',
        'ACCESS_FINE_LOCATION',
        'ACCESS_COARSE_LOCATION',
        'ACCESS_BACKGROUND_LOCATION',
        'SYSTEM_ALERT_WINDOW',
      ];
      final found = permissions
          .where((p) => forbidden.any((f) => p == 'android.permission.$f'))
          .toList();
      expect(
        found,
        isEmpty,
        reason:
            'Remove these from AndroidManifest.xml (use the system file '
            'picker, not broad storage access): $found',
      );
    });

    test('audio_service service is a mediaPlayback foreground service', () {
      final tag = _element(
        manifest,
        'service',
        'com.ryanheise.audioservice.AudioService"',
      );
      expect(
        tag,
        isNotNull,
        reason:
            'Add <service android:name="com.ryanheise.audioservice.'
            'AudioService"> to AndroidManifest.xml.',
      );
      expect(
        tag,
        contains('android:foregroundServiceType="mediaPlayback"'),
        reason:
            'The service needs android:foregroundServiceType="mediaPlayback".',
      );
      expect(
        tag,
        contains('android:exported="true"'),
        reason:
            'audio_service requires exported="true" so media controllers '
            '(Bluetooth, Android Auto, system UI) can bind.',
      );
      expect(
        manifest,
        contains('android.media.browse.MediaBrowserService'),
        reason: 'The service needs the MediaBrowserService intent filter.',
      );
    });

    test('media button receiver exists', () {
      final tag = _element(
        manifest,
        'receiver',
        'com.ryanheise.audioservice.MediaButtonReceiver',
      );
      expect(
        tag,
        isNotNull,
        reason: 'Add the audio_service MediaButtonReceiver <receiver>.',
      );
      expect(tag, contains('android:exported="true"'));
      expect(manifest, contains('android.intent.action.MEDIA_BUTTON'));
    });

    test('main activity extends AudioServiceActivity', () {
      final activity = _read(
        'android/app/src/main/kotlin/me/nafiulis/golpo/MainActivity.kt',
      );
      expect(
        activity,
        contains('AudioServiceActivity()'),
        reason:
            'audio_service needs MainActivity to extend '
            'com.ryanheise.audioservice.AudioServiceActivity so the UI and '
            'the service share one Flutter engine.',
      );
    });

    // PLY-203: the playback notification's small icon (named in
    // playbackServiceConfig as drawable/ic_stat_golpo).
    test('notification icon exists and is kept in release builds', () {
      final icon = _read('android/app/src/main/res/drawable/ic_stat_golpo.xml');
      expect(icon, contains('<vector'));
      expect(
        _read('android/app/src/main/res/raw/keep.xml'),
        contains('@drawable/ic_stat_golpo'),
        reason:
            'audio_service looks the icon up by name; res/raw/keep.xml must '
            'keep it from the resource shrinker.',
      );
    });

    // PLY-211: the Add bookmark button's icons, named by the handler's
    // constants (audio_service resolves them by name at run time).
    for (final icon in [addBookmarkIcon, bookmarkAddedIcon]) {
      final name = icon.split('/').last;
      test('$name is a theme-free vector kept in release builds', () {
        final xml = _read('android/app/src/main/res/drawable/$name.xml');
        expect(xml, contains('<vector'));
        expect(
          xml,
          isNot(contains('?attr/')),
          reason: 'Notification icons cannot use theme attributes.',
        );
        expect(xml, isNot(contains('?android:attr/')));
        expect(
          _read('android/app/src/main/res/raw/keep.xml'),
          contains('@drawable/$name'),
          reason: 'res/raw/keep.xml must keep $name from the shrinker.',
        );
      });
    }

    test('audio_service button drawables are kept in release builds', () {
      expect(
        _read('android/app/src/main/res/raw/keep.xml'),
        contains('@drawable/audio_service_*'),
        reason:
            'audio_service names its button drawables at run time '
            '(play, pause, skip, rewind, forward).',
      );
    });

    test('tapping the notification returns to the one activity', () {
      final tag = _element(manifest, 'activity', '.MainActivity');
      expect(tag, isNotNull);
      expect(
        tag,
        contains('android:launchMode="singleTop"'),
        reason:
            'A notification tap must reach the running activity through '
            'onNewIntent (audio_service reports it as notificationClicked), '
            'not stack a second one.',
      );
    });
  });

  group('Android backup exclusions (plugin secure storage, PLG-307)', () {
    // The shared-preferences files flutter_secure_storage writes with the
    // app's options (default names: no storageNamespace or
    // sharedPreferencesName, asserted in
    // test/platform/secure_storage/flutter_secure_key_value_store_test.dart).
    const secureFiles = [
      'FlutterSecureStorage.xml',
      'FlutterSecureKeyStorage.xml',
      'FlutterSecureStorageConfiguration.xml',
      'FlutterSecureStorageConfiguration:FlutterSecureStorage.xml',
    ];
    final application = _element(manifest, 'application', 'android:label')!;

    Set<String> excluded(String xml) =>
        RegExp(r'<exclude\s+domain="sharedpref"\s+path="([^"]+)"\s*/>')
            .allMatches(xml)
            .map((m) => m.group(1)!)
            .toSet();

    test('backup is not switched off and both rule files are referenced', () {
      expect(application, isNot(contains('android:allowBackup="false"')));
      expect(
        application,
        contains('android:fullBackupContent="@xml/backup_rules"'),
        reason: 'Android 11 and lower read android:fullBackupContent.',
      );
      expect(
        application,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
        reason: 'Android 12 and higher read android:dataExtractionRules.',
      );
    });

    test('Auto Backup (Android 11 and lower) excludes the secure store', () {
      final rules = _read('android/app/src/main/res/xml/backup_rules.xml');
      expect(rules, contains('<full-backup-content>'));
      expect(excluded(rules), containsAll(secureFiles));
      expect(rules, isNot(contains('<include')));
    });

    for (final section in const ['cloud-backup', 'device-transfer']) {
      test('$section (Android 12 and higher) excludes the secure store', () {
        final rules = _read(
          'android/app/src/main/res/xml/data_extraction_rules.xml',
        );
        final m = RegExp(
          '<$section>(.*?)</$section>',
          dotAll: true,
        ).firstMatch(rules);
        expect(m, isNotNull, reason: 'data_extraction_rules needs <$section>');
        expect(excluded(m!.group(1)!), containsAll(secureFiles));
        expect(m.group(1), isNot(contains('<include')));
      });
    }
  });

  group('Android Gradle', () {
    test('minSdk is 26', () {
      expect(
        RegExp(r'minSdk\s*=\s*26\b').hasMatch(gradle),
        isTrue,
        reason: 'app/android/app/build.gradle.kts must set minSdk = 26.',
      );
    });

    test('application id is me.nafiulis.golpo', () {
      expect(gradle, contains('applicationId = "me.nafiulis.golpo"'));
    });
  });

  group('iOS', () {
    test('UIBackgroundModes contains audio', () {
      final m = RegExp(
        r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(plist);
      expect(
        m,
        isNotNull,
        reason: 'Info.plist needs a UIBackgroundModes array.',
      );
      expect(
        m!.group(1),
        contains('<string>audio</string>'),
        reason: 'UIBackgroundModes must include <string>audio</string>.',
      );
    });

    test('deployment target is 16.1 everywhere it is set', () {
      final targets = RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);')
          .allMatches(pbxproj)
          .map((m) => m.group(1))
          .toSet();
      expect(
        targets,
        {'16.1'},
        reason:
            'Every IPHONEOS_DEPLOYMENT_TARGET in project.pbxproj must be '
            '16.1; found $targets.',
      );
    });

    test('app bundle id is me.nafiulis.golpo, plus the edition suffix', () {
      // The three base configurations (the Runner scheme) are the store's id;
      // the Debug-/Release- configurations of each edition, and Profile-store
      // (TestFlight for the owner's team), add the suffix
      // (ios_editions_test.dart reads what each edition resolves to).
      expect(
        RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = me\.nafiulis\.golpo;')
            .allMatches(pbxproj),
        hasLength(3),
      );
      expect(
        RegExp(
          r'PRODUCT_BUNDLE_IDENTIFIER = "me\.nafiulis\.golpo'
          r'\$\(GOLPO_BUNDLE_ID_SUFFIX\)";',
        ).allMatches(pbxproj),
        hasLength(5),
      );
    });
  });
}
