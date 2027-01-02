import 'dart:async';
import 'dart:typed_data';

import 'word_recogniser.dart';

/// A [WordRecogniser] for tests, with the port's rules: one recording at a time, one call at a time, no words after a stop.
///
/// It "hears" [words]: a word comes out once the sound that was pushed reaches its end. What the samples hold plays no part.
final class FakeWordRecogniser implements WordRecogniser {
  /// Creates a fake that hears [words], in the order of their times.
  FakeWordRecogniser({
    this.words = const [],
    this.isSupported = true,
    this.languages = const {'en'},
  });

  /// What is heard in every recording, with times from its first sample.
  List<TimedWord> words;

  @override
  bool isSupported;

  /// The languages of the speech data.
  Set<String> languages;

  /// When set, [open] fails with it.
  HearingFailureKind? openFailure;

  /// When set, the next [HearingRecording.push] or [HearingRecording.finish] fails with it, once.
  HearingFailureKind? nextFailure;

  /// When set, a push or finish answers only after the future that it gives, so that a test can stop in the middle. As in
  /// the app, the stop, and a start after it, wait until that push has ended: complete the gate before you await them.
  Future<void> Function()? gate;

  /// The files of every [open], the oldest first.
  final List<SpeechDataFiles> opened = [];

  /// Every number of threads that was asked for, the oldest first.
  final List<int> threads = [];

  /// The language of every recording, the oldest first.
  final List<String> started = [];

  /// The samples pushed in all recordings.
  int samplesHeard = 0;

  /// How many engines are open now.
  int openEngines = 0;

  @override
  Future<HearingEngine> open(SpeechDataFiles files, {int threads = 4}) async {
    if (!isSupported) {
      throw const HearingFailure(HearingFailureKind.unsupported);
    }
    opened.add(files);
    final failure = openFailure;
    if (failure != null) throw HearingFailure(failure);
    this.threads.add(threads);
    openEngines++;
    return _FakeEngine(this);
  }
}

final class _FakeEngine implements HearingEngine {
  _FakeEngine(this._owner);

  final FakeWordRecogniser _owner;
  _FakeRecording? _running;
  bool _closed = false;

  void _mustBeIdle() {
    if (_closed) throw const HearingFailure(HearingFailureKind.stopped);
    if (_running?._over == false) {
      throw const HearingFailure(HearingFailureKind.busy);
    }
  }

  @override
  Future<void> setThreads(int threads) async {
    _mustBeIdle();
    await _running?._idle;
    _owner.threads.add(threads);
  }

  @override
  Future<HearingRecording> start({required String language}) async {
    _mustBeIdle();
    final recording = _FakeRecording(_owner, after: _running?._idle);
    _running = recording;
    await recording._idle;
    if (!_owner.languages.contains(language.split(RegExp('[-_]')).first)) {
      recording._over = true;
      throw const HearingFailure(HearingFailureKind.languageUnsupported);
    }
    _owner.started.add(language);
    return recording;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _owner.openEngines--;
    await _running?.stop();
  }
}

final class _FakeRecording implements HearingRecording {
  _FakeRecording(this._owner, {Future<void>? after})
    : _idle = after ?? Future.value();

  final FakeWordRecogniser _owner;
  int _samples = 0;
  int _given = 0;
  bool _over = false;
  bool _asked = false;

  /// Done when no call is at work, in this recording or the one before.
  Future<void> _idle;

  @override
  Future<List<TimedWord>> push(Float32List samples) => _answer(samples.length);

  @override
  Future<List<TimedWord>> finish() => _answer(0, last: true);

  Future<List<TimedWord>> _answer(int samples, {bool last = false}) async {
    if (_over) throw const HearingFailure(HearingFailureKind.stopped);
    if (_asked) throw const HearingFailure(HearingFailureKind.busy);
    _asked = true;
    final ended = Completer<void>();
    _idle = ended.future;
    _samples += samples;
    _owner.samplesHeard += samples;
    try {
      await _owner.gate?.call();
      if (_over) throw const HearingFailure(HearingFailureKind.stopped);
      final failure = _owner.nextFailure;
      if (failure != null) {
        _owner.nextFailure = null;
        _over = true;
        throw HearingFailure(failure);
      }
      final heard = Duration(
        microseconds: _samples * 1000000 ~/ HearingRecording.samplesPerSecond,
      );
      final from = _given;
      while (_given < _owner.words.length &&
          _owner.words[_given].end <= heard) {
        _given++;
      }
      if (last) _over = true;
      return _owner.words.sublist(from, _given);
    } finally {
      _asked = false;
      ended.complete();
    }
  }

  @override
  Future<void> stop() async {
    _over = true;
    await _idle;
  }
}
