// The voice of the system over its channel, and what the native project files
// say about it (add-book-summaries task 4.1).
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/read_aloud/channel_system_voice.dart';
import 'package:golpo_core/golpo_core.dart';

const _channel = MethodChannel(readAloudChannelName);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late FutureOr<Object?> Function(MethodCall) answer;
  final voice = ChannelSystemVoice();

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return answer(call);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Future<VoiceOutcome> speak() => voice.speak(['One.', 'Two.'], language: 'de');

  test('sends the pieces and the language, and knows every end', () async {
    for (final outcome in VoiceOutcome.values) {
      answer = (_) => outcome.name;
      expect(await speak(), outcome);
      final sent = calls.last.arguments as Map;
      expect(calls.last.method, 'speak');
      expect(sent['pieces'], ['One.', 'Two.']);
      expect(sent['language'], 'de');
    }
    answer = (_) => 'something new';
    expect(await speak(), VoiceOutcome.failed);
  });

  test('stop names the reading that runs, and only one that runs', () async {
    final end = Completer<String>();
    answer = (call) => call.method == 'speak' ? end.future : null;
    await voice.stop();
    expect(calls, isEmpty);
    final spoken = speak();
    await voice.stop();
    expect(calls.map((c) => c.method), ['speak', 'stop']);
    expect(
      (calls.last.arguments as Map)['id'],
      (calls.first.arguments as Map)['id'],
    );
    end.complete('stopped');
    expect(await spoken, VoiceOutcome.stopped);
    await voice.stop();
    expect(calls, hasLength(2));
  });

  test(
    'an error or a missing channel is a failure, and no text is logged',
    () async {
      final logged = <String?>[];
      final print = debugPrint;
      debugPrint = (message, {wrapWidth}) => logged.add(message);
      addTearDown(() => debugPrint = print);
      answer = (_) => throw PlatformException(code: 'One.', message: 'Two.');
      expect(await speak(), VoiceOutcome.failed);
      messenger.setMockMethodCallHandler(_channel, null);
      expect(await speak(), VoiceOutcome.failed);
      expect(logged, hasLength(2));
      expect(logged.join(), isNot(anyOf(contains('One.'), contains('Two.'))));
    },
  );

  test(
    'Android may see the speech service, and both sides name the channel',
    () {
      const android = 'android/app/src/main';
      expect(
        File('$android/AndroidManifest.xml').readAsStringSync(),
        contains('android.intent.action.TTS_SERVICE'),
      );
      for (final file in [
        '$android/kotlin/me/nafiulis/golpo/readaloud/ReadAloudChannel.kt',
        'ios/Runner/ReadAloud/ReadAloudChannel.swift',
      ]) {
        expect(
          File(file).readAsStringSync(),
          contains('"$readAloudChannelName"'),
        );
      }
    },
  );
}
