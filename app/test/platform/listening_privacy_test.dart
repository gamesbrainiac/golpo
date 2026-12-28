@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The privacy declarations of "Find the place by listening" (locate-by-listening
/// design D10, docs/platform-config.md "Privacy declarations").
///
/// The feature turns a few seconds of the audiobook into words on the
/// device. The iPhone app needs the speech text and nothing else: no microphone
/// text, no new line in Apple's privacy manifest. Android demands
/// `RECORD_AUDIO` for it (owner's yes of 2026-12-28, design D6): that stands in
/// one manifest, is asked for in one place, and no service may use the
/// microphone. Each rule is a function of file TEXT, so a test can hand it a
/// planted copy and see it fail. The source-level rules of the Swift code are
/// in `ios/listening_sources_test.dart`; the first rule here is the same
/// one for every plist of the iPhone app.

const _speechKey = 'NSSpeechRecognitionUsageDescription';
const _microphoneKey = 'NSMicrophoneUsageDescription';

/// What `ios/Runner/PrivacyInfo.xcprivacy` said before this feature, as the
/// keys, strings and values in file order. A new reason or category is a
/// decision for the owner (it changes what the store shows), so it is made
/// here on purpose, in the same change as the use that needs it.
const _privacyManifestTokens = [
  'dict',
  'key NSPrivacyTracking',
  'false',
  'key NSPrivacyTrackingDomains',
  'array-empty',
  'key NSPrivacyCollectedDataTypes',
  'array-empty',
  'key NSPrivacyAccessedAPITypes',
  'array',
  'dict',
  'key NSPrivacyAccessedAPIType',
  'string NSPrivacyAccessedAPICategoryDiskSpace',
  'key NSPrivacyAccessedAPITypeReasons',
  'array',
  'string E174.1',
  'dict',
  'key NSPrivacyAccessedAPIType',
  'string NSPrivacyAccessedAPICategoryFileTimestamp',
  'key NSPrivacyAccessedAPITypeReasons',
  'array',
  'string C617.1',
  'string 3B52.1',
  'dict',
  'key NSPrivacyAccessedAPIType',
  'string NSPrivacyAccessedAPICategoryUserDefaults',
  'key NSPrivacyAccessedAPITypeReasons',
  'array',
  'string CA92.1',
];

/// Why [plist] (the main Info.plist) lacks the speech text, or null.
String? speechTextProblem(String plist) {
  final match = RegExp('<key>$_speechKey</key>\\s*<string>([^<]*)</string>')
      .firstMatch(plist);
  if (match == null) {
    return 'Info.plist has no $_speechKey with a text: on iOS 16.1 to 18 the '
        'system ends the app at the question.';
  }
  if (match.group(1)!.trim().isEmpty) {
    return '$_speechKey is empty.';
  }
  return null;
}

/// Why [plist] asks for the microphone, or null.
String? microphoneProblem(String plist) => plist.contains(_microphoneKey)
    ? 'A plist has $_microphoneKey: listening never uses the microphone.'
    : null;

/// The tokens of a privacy manifest: keys and strings with their text, the
/// values and the arrays, without comments and white space.
List<String> manifestTokens(String manifest) {
  final bare = manifest.replaceAll(RegExp('<!--.*?-->', dotAll: true), '');
  return [
    for (final m in RegExp(
      r'<(key|string)>([^<]*)</\1>|<(true|false)/>|<(array)/>|<(array|dict)>',
    ).allMatches(bare))
      if (m.group(1) != null)
        '${m.group(1)} ${m.group(2)}'
      else if (m.group(3) != null)
        m.group(3)!
      else if (m.group(4) != null)
        'array-empty'
      else
        m.group(5)!,
  ];
}

/// Why the privacy manifest differs from the pinned one, or null.
String? manifestProblem(String manifest) {
  final tokens = manifestTokens(manifest);
  for (var i = 0; i < tokens.length || i < _privacyManifestTokens.length; i++) {
    final found = i < tokens.length ? tokens[i] : '(end of file)';
    final wanted = i < _privacyManifestTokens.length
        ? _privacyManifestTokens[i]
        : '(end of file)';
    if (found != wanted) {
      return 'PrivacyInfo.xcprivacy changed at token $i: found "$found", '
          'wanted "$wanted". Listening adds nothing to it (design D10).';
    }
  }
  return null;
}

/// What is wrong with the microphone in [manifests] (by their folder under
/// `android/app/src`): `RECORD_AUDIO` belongs in `main`, once, and nothing may
/// record in the background.
List<String> microphoneProblems(Map<String, String> manifests) => [
  for (final MapEntry(:key, :value) in manifests.entries) ...[
    if (RegExp('"android.permission.RECORD_AUDIO"').allMatches(value).length !=
        (key == 'main' ? 1 : 0))
      '$key: RECORD_AUDIO',
    if (value.contains('FOREGROUND_SERVICE_MICROPHONE') ||
        RegExp(r'foregroundServiceType="[^"]*microphone').hasMatch(value))
      '$key: a service that records',
  ],
];

/// The files under [folder] that hold [text].
List<String> _filesWith(String text, String folder) => [
  for (final file in Directory(folder).listSync(recursive: true))
    if (file is File &&
        (file.path.endsWith('.dart') || file.path.endsWith('.kt')) &&
        file.readAsStringSync().contains(text))
      file.uri.pathSegments.last,
]..sort();

Map<String, String> _androidManifests() {
  final src = Directory('android/app/src');
  return {
    for (final entry in src.listSync())
      if (entry is Directory &&
          File('${entry.path}/AndroidManifest.xml').existsSync())
        entry.uri.pathSegments.where((s) => s.isNotEmpty).last: File(
          '${entry.path}/AndroidManifest.xml',
        ).readAsStringSync(),
  };
}

void main() {
  final plists = {
    'Runner/Info.plist': File('ios/Runner/Info.plist').readAsStringSync(),
    'GolpoDownloadsActivity/Info.plist': File(
      'ios/GolpoDownloadsActivity/Info.plist',
    ).readAsStringSync(),
    'Flutter/AppFrameworkInfo.plist': File('ios/Flutter/AppFrameworkInfo.plist')
        .readAsStringSync(),
  };
  final privacy = File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();

  group('iPhone', () {
    test('the app has the speech text', () {
      expect(speechTextProblem(plists['Runner/Info.plist']!), isNull);
    });

    test('no plist of the app has a microphone text', () {
      for (final MapEntry(key: name, value: text) in plists.entries) {
        expect(microphoneProblem(text), isNull, reason: name);
      }
    });

    test('the privacy manifest is the one from before listening', () {
      expect(manifestProblem(privacy), isNull);
    });

    test('a copy without the speech text fails', () {
      final without = plists['Runner/Info.plist']!.replaceAll(
        RegExp('<key>$_speechKey</key>\\s*<string>[^<]*</string>'),
        '',
      );
      expect(without, isNot(contains(_speechKey)));
      expect(speechTextProblem(without), isNotNull);
      final empty = plists['Runner/Info.plist']!.replaceFirst(
        RegExp('(<key>$_speechKey</key>\\s*<string>)[^<]*'),
        r'$1',
      );
      expect(speechTextProblem(empty), isNotNull);
    });

    test('a copy with a microphone text fails', () {
      final planted = plists['Runner/Info.plist']!.replaceFirst(
        '<key>$_speechKey</key>',
        '<key>$_microphoneKey</key>\n\t<string>Records.</string>\n'
            '\t<key>$_speechKey</key>',
      );
      expect(microphoneProblem(planted), isNotNull);
    });

    test('a changed privacy manifest fails', () {
      // A new collected data type, a new reason and a new category.
      final collected = privacy.replaceFirst(
        '<key>NSPrivacyCollectedDataTypes</key>\n\t<array/>',
        '<key>NSPrivacyCollectedDataTypes</key>\n\t<array>\n'
            '\t\t<dict><key>NSPrivacyCollectedDataType</key>'
            '<string>NSPrivacyCollectedDataTypeAudioData</string></dict>\n'
            '\t</array>',
      );
      expect(collected, isNot(privacy));
      expect(manifestProblem(collected), isNotNull);
      final reason = privacy.replaceFirst(
        '<string>CA92.1</string>',
        '<string>CA92.1</string><string>1C8F.1</string>',
      );
      expect(manifestProblem(reason), isNotNull);
      final category = privacy.replaceFirst(
        'NSPrivacyAccessedAPICategoryDiskSpace',
        'NSPrivacyAccessedAPICategorySystemBootTime',
      );
      expect(manifestProblem(category), isNotNull);
      final tracking = privacy.replaceFirst(
        '<key>NSPrivacyTracking</key>\n\t<false/>',
        '<key>NSPrivacyTracking</key>\n\t<true/>',
      );
      expect(manifestProblem(tracking), isNotNull);
      expect(manifestProblem('${privacy.trimRight()}\n'), isNull);
    });
  });

  group('Android', () {
    final manifests = _androidManifests();

    test('every build type and flavour with a manifest is looked at', () {
      expect(
        manifests.keys,
        containsAll(['main', 'debug', 'profile', 'e2e']),
        reason: 'found ${manifests.keys.toList()..sort()}',
      );
      // A manifest of a flavour or a build type that this test cannot see
      // would hide a permission: every source set must be one it knows.
      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      for (final flavour in RegExp(
        r'create\("(\w+)"\)',
      ).allMatches(gradle).map((m) => m.group(1)!)) {
        final dir = Directory('android/app/src/$flavour');
        if (dir.existsSync() &&
            File('${dir.path}/AndroidManifest.xml').existsSync()) {
          expect(manifests, contains(flavour));
        }
      }
      expect(gradle, isNot(contains('manifest.srcFile')));
    });

    test('RECORD_AUDIO stands in main, once, and no service records', () {
      expect(microphoneProblems(manifests), isEmpty);
    });

    test('a planted copy of each manifest fails', () {
      for (final MapEntry(key: name, value: text) in manifests.entries) {
        for (final (line, problem) in [
          ('android.permission.RECORD_AUDIO', 'RECORD_AUDIO'),
          (
            'android.permission.FOREGROUND_SERVICE_MICROPHONE',
            'a service that records',
          ),
        ]) {
          final planted = text.replaceFirst(
            '</manifest>',
            '<uses-permission android:name="$line"/>\n</manifest>',
          );
          // Every manifest has a closing tag, or the plant is wrong.
          expect(planted, isNot(text), reason: name);
          expect(microphoneProblems({...manifests, name: planted}), [
            '$name: $problem',
          ]);
        }
      }
    });

    test('only the switch in Settings leads to the question', () {
      expect(_filesWith('RECORD_AUDIO', 'android/app/src/main/kotlin'), [
        'AndroidSpeech.kt', // Looks whether it is there.
        'ListeningChannel.kt', // Asks.
      ]);
      expect(_filesWith('mayAskForMicrophone: true', 'lib'), [
        'listening_controller.dart',
      ]);
      // No plugin that asks for permissions.
      expect(
        File('../pubspec.lock').readAsStringSync(),
        isNot(contains('permission_handler')),
      );
    });
  });
}
