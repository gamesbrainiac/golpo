import 'dart:async';

import 'speech_window_recogniser.dart';

/// A [SpeechWindowRecogniser] for tests, with the port's rules: one request at
/// a time, and nothing is given for a request that was cancelled.
///
/// It answers from [answer], or, when that is null, waits for [complete].
final class FakeSpeechWindowRecogniser implements SpeechWindowRecogniser {
  /// Creates a fake that is ready for every language.
  FakeSpeechWindowRecogniser({
    this.supportNow = SpeechSupport.ready,
    this.supportAfterPrepare = SpeechSupport.ready,
    this.loadNow = const DeviceLoad(),
    this.answer,
  });

  /// What [support] answers.
  SpeechSupport supportNow;

  /// What [prepare] answers, and [support] from then on.
  SpeechSupport supportAfterPrepare;

  /// What [load] answers.
  DeviceLoad loadNow;

  /// The result for a request; null to answer by hand with [complete].
  FutureOr<SpeechWindowResult> Function(SpeechWindowRequest request)? answer;

  /// Locations refused with [SpeechWindowFailure.clockUncertain].
  final Set<String> unreliableFiles = {};

  /// Every request, the oldest first.
  final List<SpeechWindowRequest> requests = [];

  /// Every language [prepare] was called with, the oldest first.
  final List<String> prepared = [];

  /// How often [prepare] was allowed to ask for the microphone.
  int microphoneAllowed = 0;

  /// The set of languages in use that the last [prepare] was given.
  Set<String> lastLanguagesInUse = const {};

  /// How many requests were cancelled while they ran.
  int cancelled = 0;

  Completer<SpeechWindowResult>? _running;

  /// Whether a request waits for its result.
  bool get isRunning => _running != null;

  /// Ends the running request with [result]. Ignored when none runs, like the
  /// late answer of a real device.
  void complete(SpeechWindowResult result) {
    final running = _running;
    _running = null;
    running?.complete(result);
  }

  @override
  Future<SpeechSupport> support(String language) async => supportNow;

  @override
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  }) async {
    prepared.add(language);
    if (mayAskForMicrophone) microphoneAllowed++;
    lastLanguagesInUse = languagesInUse;
    return supportNow = supportAfterPrepare;
  }

  @override
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request) {
    _cancel();
    requests.add(request);
    if (supportNow != SpeechSupport.ready) {
      return Future.value(
        const SpeechWindowFailed(SpeechWindowFailure.notReady),
      );
    }
    if (unreliableFiles.contains(request.location)) {
      return Future.value(
        const SpeechWindowFailed(SpeechWindowFailure.clockUncertain),
      );
    }
    final mine = _running = Completer<SpeechWindowResult>();
    final answer = this.answer;
    if (answer != null) unawaited(_answer(mine, answer, request));
    return mine.future;
  }

  Future<void> _answer(
    Completer<SpeechWindowResult> mine,
    FutureOr<SpeechWindowResult> Function(SpeechWindowRequest) answer,
    SpeechWindowRequest request,
  ) async {
    final result = await answer(request);
    if (identical(_running, mine)) complete(result);
  }

  @override
  Future<void> cancel() async => _cancel();

  void _cancel() {
    if (_running == null) return;
    cancelled++;
    complete(const SpeechWindowCancelled());
  }

  @override
  Future<DeviceLoad> load() async => loadNow;
}
