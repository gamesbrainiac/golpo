@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the iPhone's listening code must never do (spec "Only the book's own
/// audio, only on the device"). Its rules run in `make test-ios-rules`.
void main() {
  final sources = {
    for (final file in Directory('ios/Runner/Listening').listSync())
      if (file is File && file.path.endsWith('.swift'))
        file.uri.pathSegments.last: file.readAsStringSync(),
  };

  test('every file is part of the app', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    expect(sources, isNotEmpty);
    for (final name in sources.keys) {
      expect(project, contains('$name in Sources */,'));
    }
  });

  test('no microphone, no audio session, no file and no log', () {
    const never = [
      'AVAudioSession',
      'AVAudioEngine',
      'AVAudioRecorder',
      'AVCapture',
      'inputNode',
      'AVAssetWriter',
      'forWriting',
      'write(',
      'print(',
      'NSLog',
      'os_log',
      'Logger(',
      'localizedDescription',
      'userInfo',
      'debugDescription',
      'URLSession',
    ];
    for (final MapEntry(key: name, value: text) in sources.entries) {
      for (final word in never) {
        expect(text, isNot(contains(word)), reason: '$word in $name');
      }
    }
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      isNot(contains('NSMicrophoneUsageDescription')),
    );
  });

  test('the old way stays on the device and asks only in prepare', () {
    final legacy = sources['LegacySpeechEngine.swift']!;
    expect(legacy, contains('request.requiresOnDeviceRecognition = true'));
    final all = sources.values.join();
    expect('RecognitionRequest()'.allMatches(all), hasLength(1));
    expect(all, isNot(contains('SFSpeechURLRecognitionRequest')));
    expect('requestAuthorization'.allMatches(all), hasLength(1));
    expect('.askPermission()'.allMatches(all), hasLength(1));
    // Without its text the system ends the app at the question.
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      contains('<key>NSSpeechRecognitionUsageDescription</key>'),
    );
  });
}
