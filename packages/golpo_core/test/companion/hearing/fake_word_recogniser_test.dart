@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

const _files = SpeechDataFiles(
  recogniser: '/private/listener/en.tzf',
  voiceDetector: '/private/listener/vad.onnx',
);

TimedWord _word(String text, int start, int end) => TimedWord(
  text,
  start: Duration(seconds: start),
  end: Duration(seconds: end),
);

Float32List _seconds(int count) =>
    Float32List(count * HearingRecording.samplesPerSecond);

Matcher _fails(HearingFailureKind kind) =>
    throwsA(isA<HearingFailure>().having((e) => e.kind, 'kind', kind));

void main() {
  final words = [_word('My', 0, 1), _word('dear', 1, 3), _word('friend', 3, 5)];

  test('words come out once their sound was pushed', () async {
    final fake = FakeWordRecogniser(words: words);
    final engine = await fake.open(_files, threads: 2);
    final recording = await engine.start(language: 'en-GB');
    expect(await recording.push(_seconds(2)), [words[0]]);
    expect(await recording.push(_seconds(3)), [words[1], words[2]]);
    expect(await recording.finish(), isEmpty);
    await expectLater(
      recording.push(_seconds(1)),
      _fails(HearingFailureKind.stopped),
    );
    await engine.setThreads(4);
    expect(fake.threads, [2, 4]);
    expect(fake.started, ['en-GB']);
    expect(fake.samplesHeard, 5 * HearingRecording.samplesPerSecond);
    await engine.close();
    await engine.close();
    expect(fake.openEngines, 0);
  });

  test('one recording and one call at a time', () async {
    final fake = FakeWordRecogniser(words: words);
    final engine = await fake.open(_files);
    final recording = await engine.start(language: 'en');
    await expectLater(
      engine.start(language: 'en'),
      _fails(HearingFailureKind.busy),
    );
    await expectLater(engine.setThreads(1), _fails(HearingFailureKind.busy));
    final gate = Completer<void>();
    fake.gate = () => gate.future;
    final first = recording.push(_seconds(1));
    await expectLater(
      recording.push(_seconds(1)),
      _fails(HearingFailureKind.busy),
    );
    final stopped = expectLater(first, _fails(HearingFailureKind.stopped));
    final order = <String>[];
    final stop = recording.stop().then((_) => order.add('stopped'));
    final next = engine.start(language: 'en').then((recording) {
      order.add('started');
      return recording;
    });
    await expectLater(
      engine.start(language: 'en'),
      _fails(HearingFailureKind.busy),
    );
    expect(order, isEmpty);
    fake.gate = null;
    gate.complete();
    await stopped;
    await stop;
    // Nothing of the old sound is in the new recording.
    expect(await (await next).finish(), isEmpty);
    expect(order, unorderedEquals(['stopped', 'started']));
  });

  test('failures that a test asks for', () async {
    final fake = FakeWordRecogniser(isSupported: false);
    await expectLater(
      fake.open(_files),
      _fails(HearingFailureKind.unsupported),
    );
    fake
      ..isSupported = true
      ..openFailure = HearingFailureKind.dataUnusable;
    await expectLater(
      fake.open(_files),
      _fails(HearingFailureKind.dataUnusable),
    );
    fake.openFailure = null;
    final engine = await fake.open(_files);
    await expectLater(
      engine.start(language: 'de'),
      _fails(HearingFailureKind.languageUnsupported),
    );
    final recording = await engine.start(language: 'en');
    fake.nextFailure = HearingFailureKind.internal;
    await expectLater(
      recording.push(_seconds(1)),
      _fails(HearingFailureKind.internal),
    );
    await engine.start(language: 'en');
  });

  test('nothing names a file or a word', () {
    expect('$_files', 'SpeechDataFiles');
    expect('${_word('secret', 1, 2)}', isNot(contains('secret')));
    expect(
      '${const HearingFailure(HearingFailureKind.dataMissing)}',
      'HearingFailure(dataMissing)',
    );
  });
}
