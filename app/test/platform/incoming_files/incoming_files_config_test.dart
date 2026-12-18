// Source-tree assertions for share sheet and open-in (LIB-213): what the
// Android manifest and the iOS Info.plist declare, and that the Kotlin and
// Swift sides use the channel the Dart adapter calls. Run on the host; what
// the system really delivers is only observable on a device (see
// integration_test/incoming_files_test.dart, not run here).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/incoming_files/method_channel_incoming_files.dart';

String _read(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    fail('Expected $path (tests run from app/).');
  }
  return file.readAsStringSync();
}

/// The bodies of every `<intent-filter>` of the element that contains
/// [activityName].
List<String> _filtersOf(String manifest, String activityName) {
  final start = manifest.indexOf('android:name="$activityName"');
  expect(start, greaterThan(-1), reason: '$activityName is not declared');
  final end = manifest.indexOf('</activity>', start);
  return [
    for (final m in RegExp(
      '<intent-filter\\b.*?</intent-filter>',
      dotAll: true,
    ).allMatches(manifest.substring(start, end)))
      m.group(0)!,
  ];
}

void main() {
  final manifest = _read('android/app/src/main/AndroidManifest.xml');
  final plist = _read('ios/Runner/Info.plist');
  late final List<String> filters;
  setUpAll(() => filters = _filtersOf(manifest, '.MainActivity'));

  List<String> actionsOf(String filter) => [
    for (final m in RegExp(
      r'<action android:name="([^"]+)"',
    ).allMatches(filter))
      m.group(1)!,
  ];

  group('Android intent filters', () {
    test('the activity opens audio from a content URI (open with)', () {
      final view = filters.where(
        (f) => actionsOf(f).contains('android.intent.action.VIEW'),
      );
      expect(view, hasLength(1));
      final f = view.single;
      expect(f, contains('android.intent.category.DEFAULT'));
      expect(f, contains('<data android:scheme="content"/>'));
      expect(f, contains('<data android:mimeType="audio/*"/>'));
    });

    test('the activity takes one or several shared audio files', () {
      final send = filters.where(
        (f) => actionsOf(f).contains('android.intent.action.SEND'),
      );
      expect(send, hasLength(1));
      final f = send.single;
      expect(actionsOf(f), contains('android.intent.action.SEND_MULTIPLE'));
      expect(f, contains('android.intent.category.DEFAULT'));
      expect(f, contains('<data android:mimeType="audio/*"/>'));
    });

    test('nothing is accepted from a file path, and no .golpo type here', () {
      for (final f in filters) {
        expect(f, isNot(contains('android:scheme="file"')));
        expect(f, isNot(contains('golpo')));
        expect(f, isNot(contains('android:pathPattern')));
      }
    });

    test('no storage permission is requested for it', () {
      expect(manifest, isNot(contains('READ_EXTERNAL_STORAGE')));
      expect(manifest, isNot(contains('READ_MEDIA_AUDIO')));
      expect(manifest, isNot(contains('MANAGE_EXTERNAL_STORAGE')));
    });

    test('the activity handles an intent while it runs (single top)', () {
      expect(manifest, contains('android:launchMode="singleTop"'));
      expect(
        _read('android/app/src/main/kotlin/me/nafiulis/golpo/MainActivity.kt'),
        allOf(contains('override fun onNewIntent'), contains('accept(intent)')),
      );
    });
  });

  group('iOS document types', () {
    test('Info.plist declares audio as a document type golpo can view', () {
      final types = RegExp(
        r'<key>CFBundleDocumentTypes</key>\s*<array>(.*?)</array>\s*<key>CFBundleExecutable',
        dotAll: true,
      ).firstMatch(plist);
      expect(types, isNotNull, reason: 'CFBundleDocumentTypes is missing');
      final body = types!.group(1)!;
      expect(body, contains('<key>CFBundleTypeRole</key>'));
      expect(body, contains('<string>Viewer</string>'));
      for (final uti in const [
        'public.audio',
        'public.mp3',
        'com.apple.m4a-audio',
        'com.apple.m4b-audio',
        'org.xiph.flac',
      ]) {
        expect(body, contains('<string>$uti</string>'));
      }
    });

    test('files are opened as copies, not in place (design L9)', () {
      expect(
        plist,
        matches(
          RegExp(r'<key>LSSupportsOpeningDocumentsInPlace</key>\s*<false/>'),
        ),
      );
    });
  });

  test('Dart, Kotlin and Swift use the same channel', () {
    expect(incomingFilesChannelName, 'me.nafiulis.golpo/incoming_files');
    final kotlin = _read(
      'android/app/src/main/kotlin/me/nafiulis/golpo/IncomingFilesChannel.kt',
    );
    expect(kotlin, contains('"$incomingFilesChannelName"'));
    expect(
      _read('ios/Runner/AppDelegate.swift'),
      contains(incomingFilesChannelName),
    );
  });
}
