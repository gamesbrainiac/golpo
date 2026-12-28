@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/listening/channel_speech_window_recogniser.dart';
import 'package:golpo_core/golpo_core.dart';

const _channel = MethodChannel(listeningChannelName);

SpeechWindowRequest _request([String location = '/books/a.mp3']) =>
    SpeechWindowRequest.before(
      const Duration(seconds: 720),
      location: location,
      language: 'en-GB',
    );

Matcher _failed(SpeechWindowFailure reason) =>
    isA<SpeechWindowFailed>().having((f) => f.reason, 'reason', reason);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late FutureOr<Object?> Function(MethodCall) answer;
  late ChannelSpeechWindowRecogniser recogniser;

  setUp(() {
    calls.clear();
    answer = (_) => null;
    recogniser = ChannelSpeechWindowRecogniser();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      return answer(call);
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Map<Object?, Object?> argumentsOf(String method) =>
      calls.lastWhere((c) => c.method == method).arguments as Map;

  test('the channel name is the one of the design', () {
    expect(listeningChannelName, 'golpo/listening');
  });

  for (final support in SpeechSupport.values) {
    test('support and prepare answer ${support.name}', () async {
      answer = (_) => support.name;
      expect(await recogniser.support('en'), support);
      expect(argumentsOf('support'), {'language': 'en'});
      expect(
        await recogniser.prepare('en', languagesInUse: {'en', 'de'}),
        support,
      );
      expect(argumentsOf('prepare'), {
        'language': 'en',
        'languagesInUse': ['en', 'de'],
      });
    });
  }

  test('prepare sends the leave to ask for the microphone only when it is '
      'given', () async {
    answer = (_) => 'ready';
    await recogniser.prepare('en', mayAskForMicrophone: true);
    expect(argumentsOf('prepare'), {
      'language': 'en',
      'languagesInUse': <String>[],
      'mayAskForMicrophone': true,
    });
  });

  test('offered: what Android says, and no where nobody answers', () async {
    answer = (_) => true;
    expect(await listeningOffered(), isTrue);
    answer = (_) => false;
    expect(await listeningOffered(), isFalse);
    answer = (_) => throw PlatformException(code: 'x');
    expect(await listeningOffered(), isFalse);
    messenger.setMockMethodCallHandler(_channel, null);
    expect(await listeningOffered(), isFalse);
  });

  test('a linked file of Android goes over as its address', () async {
    answer = (_) => {'words': <Object?>[]};
    await recogniser.recognise(_request('content://media/external/audio/1'));
    expect(
      argumentsOf('recognise')['location'],
      'content://media/external/audio/1',
    );
  });

  group('prepare says why language data did not come', () {
    late List<String> problems;
    setUp(() {
      problems = [];
      recogniser = ChannelSpeechWindowRecogniser(onProblem: problems.add);
    });

    test('by names and numbers', () async {
      for (final cause in [
        'download NSURLErrorDomain -1009',
        'reserve SFSpeechErrorDomain 16; download a.B 1 < c.D -2',
      ]) {
        answer = (_) => {
          'support': 'needsDownload',
          'cause': cause,
          'system': 'DictationTranscriber',
        };
        expect(await recogniser.prepare('en'), SpeechSupport.needsDownload);
        expect(
          problems.removeLast(),
          'Language data for listening: DictationTranscriber: $cause',
        );
      }
    });

    test('and never by a sentence', () async {
      for (final cause in ['the words of it', 'download the words', 7]) {
        answer = (_) => {'support': 'needsDownload', 'cause': cause};
        await recogniser.prepare('en');
        expect(
          problems.removeLast(),
          'Language data for listening: unknown system: unclear',
        );
      }
    });

    test('and nothing when all went well', () async {
      answer = (_) => {'support': 'ready', 'system': 'SpeechTranscriber'};
      expect(await recogniser.prepare('en'), SpeechSupport.ready);
      expect(problems, isEmpty);
    });
  });

  test('facts are one line of names and numbers', () async {
    answer = (_) => [
      {
        'download': 'NSURLErrorDomain -1009',
        'format': '16000x1',
        'system': 'SpeechTranscriber',
        'status': 'the words of the book',
        'other': 'x',
      },
      {'system': 'DictationTranscriber', 'installed': 'yes'},
      {
        'system': 'SpeechRecognizer',
        'misses': '1',
        'read': '520ms',
        'limit': '3000ms',
      },
    ];
    expect(
      await recogniser.facts('en'),
      'SpeechTranscriber status=unclear format=16000x1 '
      'download=NSURLErrorDomain -1009; DictationTranscriber installed=yes; '
      'SpeechRecognizer limit=3000ms read=520ms misses=1',
    );
    expect(argumentsOf('facts'), {'language': 'en'});
    answer = (_) => 'x';
    expect(await recogniser.facts('en'), 'none');
  });

  test('an unknown, missing or failing answer means unsupported', () async {
    for (final odd in <Object?>['later', null, 7]) {
      answer = (_) => odd;
      expect(await recogniser.support('en'), SpeechSupport.deviceUnsupported);
    }
    answer = (_) => throw PlatformException(code: 'x');
    expect(await recogniser.prepare('en'), SpeechSupport.deviceUnsupported);
  });

  test(
    'without a native side nothing is possible, and nothing throws',
    () async {
      messenger.setMockMethodCallHandler(_channel, null);
      expect(await recogniser.support('en'), SpeechSupport.deviceUnsupported);
      expect(await recogniser.prepare('en'), SpeechSupport.deviceUnsupported);
      expect(
        await recogniser.recognise(_request()),
        _failed(SpeechWindowFailure.notReady),
      );
      expect(await recogniser.load(), const DeviceLoad());
      await recogniser.cancel();
    },
  );

  group('recognise', () {
    test('sends the window and reads the words with their times', () async {
      answer = (_) => {
        'words': [
          {'text': 'The', 'startMs': 120, 'endMs': 300.4, 'confidence': 0.9},
          {'text': 'fox.'},
          {'startMs': 1},
          {'text': 'ran', 'startMs': double.nan},
        ],
        'system': 'SpeechTranscriber',
      };
      final result = await recogniser.recognise(_request());
      final sent = argumentsOf('recognise');
      expect(sent.remove('id'), isA<int>());
      expect(sent, {
        'location': '/books/a.mp3',
        'startMs': 705000,
        'endMs': 720000,
        'language': 'en-GB',
      });
      expect((result as SpeechWindowWords).system, 'SpeechTranscriber');
      final words = result.words;
      expect(words.map((w) => w.text), ['The', 'fox.', 'ran']);
      expect((words[0].startMs, words[0].endMs), (120, 300));
      expect(words[0].confidence, 0.9);
      expect((words[1].startMs, words[1].endMs), (null, null));
      expect(words[2].startMs, isNull);
    });

    test('silence is a result without words', () async {
      answer = (_) => {'words': <Object?>[]};
      final result = await recogniser.recognise(_request());
      expect((result as SpeechWindowWords).words, isEmpty);
    });

    for (final reason in SpeechWindowFailure.values) {
      test('answers the reason ${reason.name}', () async {
        answer = (_) => {'failure': reason.name};
        expect(await recogniser.recognise(_request()), _failed(reason));
      });
    }

    test('a failure has its technical cause, and no sentence', () async {
      Future<SpeechWindowFailed> failed(Object? cause) async {
        answer = (_) => {
          'failure': 'failed',
          'cause': cause,
          'system': 'DictationTranscriber',
        };
        return await recogniser.recognise(_request()) as SpeechWindowFailed;
      }

      for (final cause in [
        'no-audio-format',
        'SFSpeechErrorDomain 1',
        'SFSpeechErrorDomain 1 < com.apple.x_y -7 < Deep 3',
      ]) {
        final result = await failed(cause);
        expect(result.cause, cause);
        expect(result.system, 'DictationTranscriber');
        expect(
          '$result',
          'SpeechWindowFailed(failed, $cause, DictationTranscriber)',
        );
      }
      for (final text in ['She ran home', 'word word 1', '', 'a 1\nb', 7]) {
        expect((await failed(text)).cause, 'unclear', reason: '"$text"');
      }
      expect((await failed(null)).cause, isNull);
    });

    test('has what is known about the audio, names and numbers only', () async {
      answer = (_) => {
        'failure': 'audioUnreadable',
        'cause': 'open-audio 2003334207; AVFoundationErrorDomain -11829',
        'audio': {
          'kind': 'mp4',
          'codec': 'aach',
          'rate': 44100,
          'channels': 2,
          'ms': 15000,
          'megabytes': 450,
          'minutes': 620,
          'openMs': 210,
        },
        'times': {'wait': 400, 'cut': 260, 'recognise': 480},
      };
      final failed =
          await recogniser.recognise(_request()) as SpeechWindowFailed;
      expect(
        failed.cause,
        'open-audio 2003334207; AVFoundationErrorDomain -11829',
      );
      final audio = failed.audio!;
      expect((audio.kind, audio.codec), ('mp4', 'aach'));
      expect((audio.sampleRate, audio.channels), (44100, 2));
      expect(audio.read, const Duration(seconds: 15));
      expect((audio.megabytes, audio.minutes), (450, 620));
      expect(
        [audio.opened, audio.waited, audio.cut, audio.recognised],
        [
          for (final ms in [210, 400, 260, 480]) Duration(milliseconds: ms),
        ],
      );

      answer = (_) => {
        'words': <Object?>[],
        'audio': {'kind': '/books/a.mp3', 'codec': 7, 'rate': 'x'},
      };
      final words = await recogniser.recognise(_request()) as SpeechWindowWords;
      expect(words.audio!.kind, isNull);
      expect(words.audio!.codec, isNull);
      expect(words.audio!.sampleRate, isNull);
    });

    test('a second try names the recogniser to leave out', () async {
      answer = (_) => {'words': <Object?>[]};
      await recogniser.recognise(_request());
      expect(argumentsOf('recognise').containsKey('avoiding'), isFalse);
      calls.clear();
      await recogniser.recognise(
        _request().again(avoiding: 'SpeechTranscriber'),
      );
      expect(argumentsOf('recognise')['avoiding'], 'SpeechTranscriber');
    });

    test('an unknown answer or an error is a failure', () async {
      for (final odd in <Object?>[
        null,
        'x',
        {'failure': 'later'},
        {'words': 3},
      ]) {
        answer = (_) => odd;
        expect(
          await recogniser.recognise(_request()),
          _failed(SpeechWindowFailure.failed),
        );
      }
      answer = (_) => throw PlatformException(code: 'x', message: 'words');
      final result = await recogniser.recognise(_request());
      expect(result, _failed(SpeechWindowFailure.failed));
      expect('$result', 'SpeechWindowFailed(failed, channel-error)');
    });

    test('names a file the way the player opens it', () async {
      answer = (_) => {'words': <Object?>[]};
      await recogniser.recognise(_request('file:///books/Part%201.mp3'));
      expect(argumentsOf('recognise')['location'], '/books/Part 1.mp3');
      await recogniser.recognise(_request('bookmark:1/a.mp3'));
      expect(argumentsOf('recognise')['location'], 'bookmark:1/a.mp3');
    });

    test('a streamed book is not on the device and asks nobody', () async {
      expect(
        await recogniser.recognise(_request('https://example.org/a.mp3')),
        _failed(SpeechWindowFailure.audioNotOnDevice),
      );
      expect(calls, isEmpty);
    });
  });

  group('cancel', () {
    late Completer<Object?> native;
    setUp(() {
      native = Completer();
      answer = (call) => call.method == 'recognise' ? native.future : null;
    });

    test('ends the request at once and drops the late answer', () async {
      final result = recogniser.recognise(_request());
      await pumpEventQueue();
      await recogniser.cancel();
      expect(await result, isA<SpeechWindowCancelled>());
      expect(argumentsOf('cancel')['id'], argumentsOf('recognise')['id']);

      final old = native;
      native = Completer();
      final next = recogniser.recognise(_request());
      var done = false;
      unawaited(next.then((_) => done = true));
      old.complete({
        'words': [
          {'text': 'late'},
        ],
      });
      await pumpEventQueue();
      expect(done, isFalse, reason: 'the late answer belongs to nobody');
      native.complete({'words': <Object?>[]});
      expect((await next as SpeechWindowWords).words, isEmpty);
    });

    test('a newer request cancels the one that runs', () async {
      final first = recogniser.recognise(_request());
      final second = recogniser.recognise(_request());
      expect(await first, isA<SpeechWindowCancelled>());
      native.complete({'words': <Object?>[]});
      expect(await second, isA<SpeechWindowWords>());
      expect(calls.map((c) => c.method), ['recognise', 'cancel', 'recognise']);
    });

    test('a cancel by the native side is one here too', () async {
      native.complete({'cancelled': true});
      expect(
        await recogniser.recognise(_request()),
        isA<SpeechWindowCancelled>(),
      );
    });

    test('without a request it asks nobody', () async {
      await recogniser.cancel();
      expect(calls, isEmpty);
    });
  });

  test('load reads low power mode and heat', () async {
    answer = (_) => {'lowPower': true, 'hot': false};
    expect(await recogniser.load(), const DeviceLoad(lowPower: true));
    answer = (_) => {'lowPower': false, 'hot': true};
    expect(await recogniser.load(), const DeviceLoad(hot: true));
    answer = (_) => 'x';
    expect(await recogniser.load(), const DeviceLoad());
  });
}
