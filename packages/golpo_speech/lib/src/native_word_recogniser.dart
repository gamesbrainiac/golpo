import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:golpo_core/golpo_core.dart';

import 'bindings.dart';

/// The [WordRecogniser] of the app: TinyASR, in an isolate for each engine.
final class NativeWordRecogniser implements WordRecogniser {
  /// Loads nothing yet.
  const NativeWordRecogniser();

  static final bool _isThere = () {
    try {
      return speechVersion() == speechApiVersion;
    } on ArgumentError {
      // This build has no library (hook/build.dart says where), or the system cannot load it.
      return false;
    }
  }();

  @override
  bool get isSupported => _isThere;

  @override
  Future<HearingEngine> open(SpeechDataFiles files, {int threads = 4}) async {
    if (!isSupported) {
      throw const HearingFailure(HearingFailureKind.unsupported);
    }
    final engine = _Engine();
    try {
      await engine._begin();
      await engine._ask(_Open(files, threads));
    } on HearingFailure {
      engine._leave();
      rethrow;
    }
    return engine;
  }
}

// What the screen's side asks of the isolate. Each gets one answer: a list of words (most often empty) or a failure.
sealed class _Request {
  const _Request();
}

final class _Open extends _Request {
  const _Open(this.files, this.threads);
  final SpeechDataFiles files;
  final int threads;
}

final class _Threads extends _Request {
  const _Threads(this.threads);
  final int threads;
}

final class _Start extends _Request {
  const _Start(this.language);
  final String language;
}

final class _Push extends _Request {
  const _Push(this.samples);
  final Float32List samples;
}

final class _Finish extends _Request {
  const _Finish();
}

final class _Stop extends _Request {
  const _Stop();
}

final class _Close extends _Request {
  const _Close();
}

typedef _Answer = ({
  int id,
  List<TimedWord> words,
  HearingFailureKind? failure,
});

final class _Engine implements HearingEngine {
  final _inbox = RawReceivePort();
  final _waiting = <int, Completer<List<TimedWord>>>{};
  final _ready = Completer<void>();
  SendPort? _worker;
  int _lastId = 0;
  bool _closed = false;
  _Recording? _running;
  Future<void>? _closing;

  Future<void> _begin() async {
    _inbox.handler = _receive;
    try {
      await Isolate.spawn(
        _work,
        _inbox.sendPort,
        onExit: _inbox.sendPort,
        debugName: 'golpo_speech',
      );
    } on IsolateSpawnException {
      throw const HearingFailure(HearingFailureKind.internal);
    }
    await _ready.future;
  }

  void _receive(Object? message) {
    switch (message) {
      case final SendPort port:
        _worker = port;
        _ready.complete();
      case final _Answer answer:
        final asked = _waiting.remove(answer.id);
        final failure = answer.failure;
        if (failure == null) {
          asked?.complete(answer.words);
        } else {
          asked?.completeError(HearingFailure(failure));
        }
      default:
        // The isolate is gone.
        _leave();
    }
  }

  void _leave() {
    _closed = true;
    _inbox.close();
    const gone = HearingFailure(HearingFailureKind.internal);
    if (!_ready.isCompleted) _ready.completeError(gone);
    for (final asked in _waiting.values) {
      asked.completeError(gone);
    }
    _waiting.clear();
  }

  Future<List<TimedWord>> _ask(_Request request) {
    final worker = _worker;
    if (_closed || worker == null) {
      return Future.error(const HearingFailure(HearingFailureKind.stopped));
    }
    final asked = _waiting[++_lastId] = Completer<List<TimedWord>>();
    worker.send((_lastId, request));
    return asked.future;
  }

  void _mustBeIdle() {
    if (_closed || _closing != null) {
      throw const HearingFailure(HearingFailureKind.stopped);
    }
    if (_running?._over == false) {
      throw const HearingFailure(HearingFailureKind.busy);
    }
  }

  @override
  Future<void> setThreads(int threads) async {
    _mustBeIdle();
    await _ask(_Threads(threads));
  }

  @override
  Future<HearingRecording> start({required String language}) async {
    _mustBeIdle();
    final recording = _running = _Recording(this);
    try {
      await _ask(_Start(language));
    } on HearingFailure {
      recording._over = true;
      rethrow;
    }
    return recording;
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _running?._over = true;
    try {
      await _ask(const _Close());
    } on HearingFailure {
      // Gone already: nothing is left to free.
    }
    _leave();
  }
}

final class _Recording implements HearingRecording {
  _Recording(this._engine);

  final _Engine _engine;
  bool _over = false;
  bool _asked = false;
  Future<void>? _stopping;

  @override
  Future<List<TimedWord>> push(Float32List samples) => _hear(_Push(samples));

  @override
  Future<List<TimedWord>> finish() async {
    final words = await _hear(const _Finish());
    _over = true;
    return words;
  }

  Future<List<TimedWord>> _hear(_Request request) async {
    if (_over) throw const HearingFailure(HearingFailureKind.stopped);
    if (_asked) throw const HearingFailure(HearingFailureKind.busy);
    _asked = true;
    try {
      final words = await _engine._ask(request);
      // Stopped while the answer was on its way.
      if (_over) throw const HearingFailure(HearingFailureKind.stopped);
      return words;
    } on HearingFailure {
      _over = true;
      rethrow;
    } finally {
      _asked = false;
    }
  }

  @override
  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    if (_over) return;
    _over = true;
    try {
      await _engine._ask(const _Stop());
    } on HearingFailure {
      // The engine is gone, and the recording with it.
    }
  }
}

/// The isolate. Requests arrive also while a push is at work: that is how a stop gets in between two pieces.
void _work(SendPort outbox) {
  final inbox = RawReceivePort();
  final worker = _Worker();
  inbox.handler = (Object? message) {
    final (id, request) = message! as (int, _Request);
    worker.take(request, (words, failure) {
      outbox.send((id: id, words: words, failure: failure));
      if (request is _Close) inbox.close();
    });
  };
  outbox.send(inbox.sendPort);
}

/// A recording of the library. The stop flag is its own, so that the next recording cannot take it back.
final class _Running {
  _Running(this.pointer);

  final Pointer<SpeechRecording> pointer;
  bool stopped = false;
}

/// Answers one request after the other, in the order they came. Only the word that a recording is to stop counts at once.
final class _Worker {
  /// Sound for the library, this many samples at a time (30 seconds).
  static const _atOnce = 30 * HearingRecording.samplesPerSecond;

  Pointer<Speech> _speech = nullptr;
  _Running? _running;
  Future<void> _turn = Future.value();

  /// Calls [reply] before the next request has its turn, so that the answers keep the order too.
  void take(
    _Request request,
    void Function(List<TimedWord> words, HearingFailureKind? failure) reply,
  ) {
    if (request is _Stop || request is _Close) _running?.stopped = true;
    _turn = _turn.then((_) async {
      try {
        reply(await _answer(request), null);
      } on HearingFailure catch (e) {
        reply(const [], e.kind);
      } on Object {
        // Never the text of an unknown error: nobody has read what is in it.
        reply(const [], HearingFailureKind.internal);
      }
    });
  }

  Future<List<TimedWord>> _answer(_Request request) async {
    switch (request) {
      case _Open(:final files, :final threads):
        _open(files, threads);
      case _Threads(:final threads):
        _check(speechSetThreads(_speech, threads));
      case _Start(:final language):
        _start(language);
      case _Push(:final samples):
        return _hear(samples, last: false);
      case _Finish():
        return _hear(Float32List(0), last: true);
      case _Stop():
        _end();
      case _Close():
        _end();
        speechClose(_speech);
        _speech = nullptr;
    }
    return const [];
  }

  void _open(SpeechDataFiles files, int threads) => using((arena) {
    final out = arena<Pointer<Speech>>();
    _check(
      speechOpen(
        files.recogniser.toNativeUtf8(allocator: arena),
        files.voiceDetector.toNativeUtf8(allocator: arena),
        threads,
        out,
      ),
    );
    _speech = out.value;
  });

  void _start(String language) => using((arena) {
    // Nothing is left of the one before, whatever ended it.
    _end();
    final out = arena<Pointer<SpeechRecording>>();
    // The speech data knows "en", not "en-GB".
    final plain = language.split(RegExp('[-_]')).first.toLowerCase();
    _check(speechStart(_speech, plain.toNativeUtf8(allocator: arena), out));
    _running = _Running(out.value);
  });

  Future<List<TimedWord>> _hear(
    Float32List samples, {
    required bool last,
  }) async {
    final running = _running;
    if (running == null) {
      throw const HearingFailure(HearingFailureKind.stopped);
    }
    final words = <TimedWord>[];
    try {
      for (var at = 0; at < samples.length; at += _atOnce) {
        final end = at + _atOnce;
        _push(
          running,
          Float32List.sublistView(
            samples,
            at,
            end < samples.length ? end : null,
          ),
        );
        await _drain(running, words);
      }
      if (last) {
        _check(speechFinish(running.pointer));
        await _drain(running, words);
        _end();
      }
    } on HearingFailure {
      _end();
      rethrow;
    }
    return words;
  }

  void _push(_Running running, Float32List samples) => using((arena) {
    final copy = arena<Float>(samples.length);
    copy.asTypedList(samples.length).setAll(0, samples);
    _check(speechPush(running.pointer, copy, samples.length));
  });

  Future<void> _drain(_Running running, List<TimedWord> words) async {
    while (true) {
      // A piece can take a second. Between two of them a stop is heard.
      await Future<void>.delayed(Duration.zero);
      if (running.stopped) {
        throw const HearingFailure(HearingFailureKind.stopped);
      }
      if (!_next(running, words)) return;
    }
  }

  bool _next(_Running running, List<TimedWord> words) => using((arena) {
    final found = arena<Pointer<SpeechWord>>();
    final count = arena<Size>();
    final code = speechNext(running.pointer, found, count);
    _check(code);
    for (var i = 0; i < count.value; i++) {
      final word = (found.value + i).ref;
      words.add(
        TimedWord(
          word.text.toDartString(length: word.textLength),
          start: Duration(milliseconds: word.startMs),
          end: Duration(milliseconds: word.endMs),
          isFinal: word.isFinal == 1,
        ),
      );
    }
    return code == speechWords;
  });

  void _end() {
    final running = _running;
    _running = null;
    if (running != null) speechEnd(running.pointer);
  }

  static void _check(int code) {
    if (code < 0) throw HearingFailure(failureOf(code));
  }
}

/// What a negative code of native/golpo_speech.h means for the port.
HearingFailureKind failureOf(int code) => switch (code) {
  -2 => HearingFailureKind.dataMissing,
  -3 => HearingFailureKind.dataUnusable,
  -4 => HearingFailureKind.languageUnsupported,
  -5 => HearingFailureKind.busy,
  // -1 and -6 would be mistakes of this file.
  _ => HearingFailureKind.internal,
};
