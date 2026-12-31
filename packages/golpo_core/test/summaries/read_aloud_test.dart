// Reading a summary aloud beside a real engine (add-book-summaries task 4.1,
// design D10): when the book pauses, and when it goes on.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

const _book = 'book';
const _other = 'other';
const _hour = Duration(hours: 1);

final class _Rig {
  _Rig() {
    for (final id in [_book, _other]) {
      source.add(
        PlayableBook(
          id: id,
          title: id,
          files: [
            PlayableFile(index: 0, location: '/$id.mp3', duration: _hour),
          ],
        ),
      );
    }
    engine = PlaybackEngine(
      backend: FakeAudioBackend(
        clock,
        durations: {'/$_book.mp3': _hour, '/$_other.mp3': _hour},
      ),
      store: FakePlaybackStore(clock, {
        _book: _hour.inMilliseconds,
        _other: _hour.inMilliseconds,
      }),
      source: source,
      clock: clock,
      settings: settings,
      activateSession: port.activate,
    );
    // The app's own interruption rules work on the same events.
    controller = AudioSessionController(
      engine: engine,
      port: port,
      settings: settings,
    );
    readAloud = ReadAloud(
      engine: engine,
      voice: voice,
      session: port,
      mixesWithOthers: () => controller.mixWithOthers,
    );
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  final port = FakeAudioSessionPort();
  final settings = InMemoryPlaybackSettingsStore();
  final voice = FakeSystemVoice();
  late final PlaybackEngine engine;
  late final AudioSessionController controller;
  late final ReadAloud readAloud;

  /// How the last reading ended; the default while it goes on.
  static const _pending = 'reading';
  Object? result = _pending;
  bool get isOver => result != _pending;

  Future<void> open({bool playing = true}) async {
    await controller.start();
    await engine.load(_book);
    await engine.play();
    if (!playing) await engine.pause();
    await settle();
  }

  Future<void> read([String text = 'Jim finds a map.']) async {
    result = _pending;
    unawaited(readAloud.read(text, language: 'en').then((r) => result = r));
    await settle();
  }

  Future<void> settle() async {
    await pumpEventQueue();
    await controller.idle;
    await pumpEventQueue();
  }

  PlaybackStatus get status => engine.state.status;

  void expectPlaying() => expect(status, PlaybackStatus.playing);
  void expectPaused() => expect(status, PlaybackStatus.paused);
}

void main() {
  late _Rig rig;

  setUp(() => rig = _Rig());
  tearDown(() async {
    await rig.readAloud.dispose();
    await rig.controller.dispose();
    await rig.engine.dispose();
  });

  test(
    'the book is silent before the voice begins, and goes on after it',
    () async {
      await rig.open();
      PlaybackStatus? atFirst;
      rig.voice.onSpeak = () => atFirst = rig.status;
      await rig.read();
      expect(atFirst, PlaybackStatus.paused);
      expect(rig.readAloud.isReading, isTrue);
      expect(rig.voice.spoken.single.language, 'en');
      rig.voice.end();
      await rig.settle();
      rig.expectPlaying();
      expect(rig.result, isNull);
      expect(rig.readAloud.isReading, isFalse);
    },
  );

  test('a book that was paused stays paused', () async {
    await rig.open(playing: false);
    final activations = rig.port.activations;
    await rig.read();
    expect(rig.port.activations, activations + 1, reason: 'asks for the sound');
    rig.voice.end();
    await rig.settle();
    rig.expectPaused();
  });

  test('without a book the summary is read all the same', () async {
    await rig.read();
    expect(rig.voice.isSpeaking, isTrue);
    rig.voice.end();
    await rig.settle();
    expect(rig.status, PlaybackStatus.idle);
    expect(rig.result, isNull);
  });

  for (final (outcome, problem) in [
    (VoiceOutcome.noVoice, ReadAloudProblem.noVoice),
    (VoiceOutcome.failed, ReadAloudProblem.failed),
    (VoiceOutcome.stopped, null),
  ]) {
    test('the book goes on when the voice ends with ${outcome.name}', () async {
      await rig.open();
      await rig.read();
      rig.voice.end(outcome);
      await rig.settle();
      expect(rig.result, problem);
      rig.expectPlaying();
    });
  }

  test('stop silences the voice, and the book goes on', () async {
    await rig.open();
    await rig.read();
    await rig.readAloud.stop();
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    expect(rig.result, isNull);
    rig.expectPlaying();
    // Nothing is left that could start it again.
    await rig.engine.pause();
    await rig.readAloud.stop();
    await rig.settle();
    rig.expectPaused();
  });

  test('stop before the voice begins', () async {
    await rig.open();
    unawaited(rig.readAloud.read('Text.', language: 'en'));
    await rig.readAloud.stop();
    await rig.settle();
    expect(rig.voice.spoken, isEmpty);
    rig.expectPlaying();
  });

  test('no sound for Golpo: nothing is read', () async {
    await rig.open(playing: false);
    rig.port.refuseActivation = true;
    await rig.read();
    expect(rig.result, ReadAloudProblem.noSound);
    expect(rig.voice.spoken, isEmpty);
    rig.expectPaused();
  });

  test('another text takes the place, and the book still goes on', () async {
    await rig.open();
    await rig.read('One.');
    await rig.read('Two.');
    expect(rig.voice.spoken.map((s) => s.pieces.single), ['One.', 'Two.']);
    rig.expectPaused();
    expect(rig.voice.isSpeaking, isTrue);
    rig.voice.end();
    await rig.settle();
    rig.expectPlaying();
  });

  test(
    'another text right after a stop is not talked over by the book',
    () async {
      await rig.open();
      await rig.read('One.');
      unawaited(rig.readAloud.stop());
      await rig.read('Two.');
      expect(rig.voice.isSpeaking, isTrue);
      rig.expectPaused();
      rig.voice.end();
      await rig.settle();
      rig.expectPlaying();
    },
  );

  for (final wasPlaying in [true, false]) {
    test('the user plays the book (it was ${wasPlaying ? '' : 'not '}playing): '
        'the voice stops', () async {
      await rig.open(playing: wasPlaying);
      await rig.read();
      await rig.engine.play();
      await rig.settle();
      expect(rig.voice.isSpeaking, isFalse);
      rig.expectPlaying();
      expect(rig.isOver, isTrue);
      await rig.engine.pause();
      await rig.settle();
      rig.expectPaused();
    });
  }

  test('play pressed while the book is still pausing', () async {
    await rig.open();
    unawaited(rig.readAloud.read('Text.', language: 'en'));
    await rig.engine.play();
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    rig.expectPlaying();
  });

  test('another book: the voice stops, and the first does not go on', () async {
    await rig.open();
    await rig.read();
    await rig.engine.load(_other);
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    expect(rig.engine.state.bookId, _other);
    expect(rig.engine.state.isPlaying, isFalse);
  });

  test('the book is closed: the voice stops', () async {
    await rig.open();
    await rig.read();
    await rig.engine.unload(_book);
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    expect(rig.status, PlaybackStatus.idle);
  });

  group('a call', () {
    Future<void> callComes() async {
      rig.port.beginInterruption(InterruptionKind.pause);
      await rig.settle();
    }

    Future<void> callEnds(InterruptionKind kind) async {
      rig.port.endInterruption(kind);
      await rig.settle();
    }

    test('stops the voice, and the book goes on after it', () async {
      await rig.open();
      await rig.read();
      await callComes();
      expect(rig.voice.isSpeaking, isFalse);
      expect(rig.isOver, isTrue);
      rig.expectPaused();
      await callEnds(InterruptionKind.pause);
      rig.expectPlaying();
    });

    test('that comes while the book is still pausing', () async {
      await rig.open();
      unawaited(rig.readAloud.read('Text.', language: 'en'));
      await callComes();
      expect(rig.voice.spoken, isEmpty);
      rig.expectPaused();
      await callEnds(InterruptionKind.pause);
      rig.expectPlaying();
    });

    test('that the system does not let the book go on after', () async {
      await rig.open();
      await rig.read();
      await callComes();
      await callEnds(InterruptionKind.unknown);
      rig.expectPaused();
    });

    test('and a book that was paused', () async {
      await rig.open(playing: false);
      await rig.read();
      await callComes();
      await callEnds(InterruptionKind.pause);
      rig.expectPaused();
    });

    test('and the user, who plays and pauses the book meanwhile', () async {
      await rig.open();
      await rig.read();
      await callComes();
      await rig.engine.play();
      await rig.engine.pause();
      await rig.settle();
      await callEnds(InterruptionKind.pause);
      rig.expectPaused();
    });

    test('and a new reading in the middle of it', () async {
      await rig.open();
      await rig.read();
      await callComes();
      await rig.read('Again.');
      await callEnds(InterruptionKind.pause);
      expect(rig.voice.isSpeaking, isTrue);
      rig.expectPaused();
      rig.voice.end();
      await rig.settle();
      rig.expectPlaying();
    });
  });

  test('headphones gone: silence, and the book stays paused', () async {
    await rig.open();
    rig.port.output = FakeOutput.wiredHeadphones;
    await rig.read();
    rig.port.disconnectOutput();
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    rig.expectPaused();
  });

  test('another app takes the sound for good', () async {
    await rig.open();
    await rig.read();
    rig.port.otherAppTakesFocus();
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    rig.expectPaused();
  });

  test('another app beside the book, when the user mixes them', () async {
    await rig.open();
    await rig.controller.setMixWithOthers(on: true);
    await rig.read();
    rig.port.otherAppTakesFocus();
    await rig.settle();
    expect(rig.voice.isSpeaking, isTrue);
    rig.voice.end();
    await rig.settle();
    rig.expectPlaying();
  });

  test('a short sound changes nothing', () async {
    await rig.open();
    await rig.read();
    rig.port
      ..beginInterruption(InterruptionKind.duck)
      ..endInterruption(InterruptionKind.duck);
    await rig.settle();
    expect(rig.voice.isSpeaking, isTrue);
  });

  test('dispose silences the voice and leaves the book', () async {
    await rig.open();
    await rig.read();
    await rig.readAloud.dispose();
    await rig.settle();
    expect(rig.voice.isSpeaking, isFalse);
    expect(rig.isOver, isTrue);
    rig.expectPaused();
  });

  group('the pieces', () {
    test('are the paragraphs, on one line each', () {
      expect(speechPieces(' One\ntwo. \n\n\n Three. \n \n'), [
        'One two.',
        'Three.',
      ]);
      expect(speechPieces(' \n\n '), isEmpty);
    });

    test('of a long paragraph end with a sentence', () {
      expect(speechPieces('He ran. "Stop!" she said. And on.', limit: 16), [
        'He ran. "Stop!"',
        'she said.',
        'And on.',
      ]);
      expect(speechPieces('他跑了。她说停。他停了。', limit: 9), ['他跑了。她说停。', '他停了。']);
    });

    test('else with a word, else inside one, never inside a character', () {
      expect(speechPieces('one two three', limit: 7), ['one two', 'three']);
      expect(speechPieces('abcdefg', limit: 3), ['abc', 'def', 'g']);
      expect(speechPieces('ab😀cd', limit: 3), ['ab', '😀c', 'd']);
    });

    test('are never too long, and nothing is lost', () {
      final text = List.generate(
        900,
        (i) => i % 13 == 0 ? 'word$i.' : 'word$i',
      ).join(' ');
      final pieces = speechPieces(text);
      expect(pieces.length, greaterThan(1));
      expect(pieces.every((p) => p.length <= speechPieceLimit), isTrue);
      expect(pieces.join(' '), text);
    });
  });
}
