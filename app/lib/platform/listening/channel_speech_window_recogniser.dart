import 'dart:async';

import 'package:flutter/services.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/audio/linked_files_player.dart';
import 'package:golpo_core/golpo_core.dart';

/// The channel `ListeningChannel.swift` and `ListeningChannel.kt` answer on.
const listeningChannelName = 'golpo/listening';

/// golpo_core's [SpeechWindowRecogniser] over the channel `golpo/listening`
/// (locate-by-listening design D1). The native side cuts the window out of the
/// file and recognises it in one call, so no audio crosses the channel.
///
/// - `support({language})` -> a [SpeechSupport] name.
/// - `prepare({language, languagesInUse, mayAskForMicrophone})` -> `{support,
///   cause, system}`: the same, afterwards, and what went wrong on the way. The
///   last argument is sent to Android only, and only when it is true.
/// - `recognise({id, location, startMs, endMs, language, avoiding})` ->
///   `{words: [{text, startMs, endMs, confidence}], system}` (only `text` is
///   always there; times count from the window's start), `{failure, cause,
///   system}` with a [SpeechWindowFailure] name, or `{cancelled: true}`; the
///   first two with `audio: {kind, codec, rate, channels, ms, megabytes,
///   minutes, openMs}` and `times: {wait, cut, recognise}` in milliseconds, see
///   [SpeechAudioFacts].
/// - `cancel({id})`.
/// - `load()` -> `{lowPower, hot}`.
/// - `facts({language})` -> `[{system, ...}]`, see [facts].
/// - `offered()` -> bool, on Android only: see [listeningOffered].
///
/// Where nobody answers (an old build, a computer) the device counts as one
/// that cannot recognise speech. A platform error could carry a path or a
/// word, so nothing of it is passed on but names and numbers.
final class ChannelSpeechWindowRecogniser implements SpeechWindowRecogniser {
  /// Creates the adapter; [channel] is a seam for tests. [onProblem] gets why
  /// language data could not be loaded, for the app's log.
  ChannelSpeechWindowRecogniser({
    this._channel = const MethodChannel(listeningChannelName),
    this._onProblem,
  });

  final MethodChannel _channel;
  final void Function(String problem)? _onProblem;

  /// Shared, so that a late answer of one adapter's request cannot be taken
  /// for another's.
  static int _lastId = 0;

  ({int id, Completer<SpeechWindowResult> result})? _running;

  @override
  Future<SpeechSupport> support(String language) =>
      _support('support', {'language': language});

  @override
  Future<SpeechSupport> prepare(
    String language, {
    Set<String> languagesInUse = const {},
    bool mayAskForMicrophone = false,
  }) => _support('prepare', {
    'language': language,
    'languagesInUse': languagesInUse.toList(),
    if (mayAskForMicrophone) 'mayAskForMicrophone': true,
  });

  Future<SpeechSupport> _support(
    String method,
    Map<String, Object?> arguments,
  ) async {
    try {
      final answer = await _channel.invokeMethod<Object?>(method, arguments);
      if (answer is Map && answer['cause'] != null) {
        final system = technicalCause(answer['system']) ?? 'unknown system';
        _onProblem?.call(
          'Language data for listening: $system: '
          '${technicalCause(answer['cause'])}',
        );
      }
      final name = answer is Map ? answer['support'] : answer;
      return SpeechSupport.values.asNameMap()[name] ??
          SpeechSupport.deviceUnsupported;
    } on Object {
      return SpeechSupport.deviceUnsupported;
    }
  }

  @override
  Future<SpeechWindowResult> recognise(SpeechWindowRequest request) {
    unawaited(cancel());
    final location = _fileOf(request.location);
    if (location == null) {
      return Future.value(
        const SpeechWindowFailed(SpeechWindowFailure.audioNotOnDevice),
      );
    }
    final running = (id: ++_lastId, result: Completer<SpeechWindowResult>());
    _running = running;
    unawaited(
      _ask(running.id, location, request).then((result) {
        // Cancelled, or replaced by a newer request: the answer is dropped.
        if (_running?.id != running.id) return;
        _running = null;
        running.result.complete(result);
      }),
    );
    return running.result.future;
  }

  Future<SpeechWindowResult> _ask(
    int id,
    String location,
    SpeechWindowRequest request,
  ) async {
    try {
      final answer = await _channel.invokeMethod<Object?>('recognise', {
        'id': id,
        'location': location,
        'startMs': request.start.inMilliseconds,
        'endMs': request.end.inMilliseconds,
        'language': request.language,
        'avoiding': ?request.avoiding,
      });
      return _resultOf(answer);
    } on MissingPluginException {
      return const SpeechWindowFailed(SpeechWindowFailure.notReady);
    } on Object {
      // Neither its code nor its message: both are free text.
      return const SpeechWindowFailed(
        SpeechWindowFailure.failed,
        cause: 'channel-error',
      );
    }
  }

  @override
  Future<void> cancel() async {
    final running = _running;
    if (running == null) return;
    _running = null;
    running.result.complete(const SpeechWindowCancelled());
    try {
      await _channel.invokeMethod<void>('cancel', {'id': running.id});
    } on Object {
      // The answer is dropped here in any case.
    }
  }

  @override
  Future<DeviceLoad> load() async {
    try {
      final answer = await _channel.invokeMethod<Object?>('load');
      if (answer is Map) {
        return DeviceLoad(
          lowPower: answer['lowPower'] == true,
          hot: answer['hot'] == true,
        );
      }
    } on Object {
      // Unknown, as on a device that reports nothing.
    }
    return const DeviceLoad();
  }

  /// What each speech recognition of the system says about [language], one
  /// line of names and numbers, to explain a failure in a test. It changes
  /// nothing, and the app itself never asks.
  Future<String> facts(String language) async {
    try {
      final answer = await _channel.invokeMethod<Object?>('facts', {
        'language': language,
      });
      return [
        for (final system in answer! as List)
          [
            for (final MapEntry(:key, :value)
                in (system as Map).cast<String, Object?>().entries.toList()
                  ..sort((a, b) => _order(a.key).compareTo(_order(b.key))))
              if (_facts.contains(key))
                key == 'system'
                    ? technicalCause(value)
                    : '$key=${technicalCause(value)}',
          ].join(' '),
      ].join('; ');
    } on Object {
      return 'none';
    }
  }

  static const _facts = [
    'system',
    'available',
    'language',
    'status',
    'installed',
    'format',
    'reserved',
    'limit',
    'reserve',
    'download',
    'read',
    'misses',
    'risk',
  ];

  static int _order(String fact) => _facts.indexOf(fact);

  /// What the native side opens: a linked file's address (`bookmark:` on
  /// iPhone, `content:` on Android) or a path; null for
  /// an address that is not a file on this device.
  static String? _fileOf(String location) =>
      isBookmarkAddress(location) || location.startsWith('content:')
      ? location
      : JustAudioBackend.localPathOf(location);

  static SpeechWindowResult _resultOf(Object? answer) {
    if (answer is Map) {
      if (answer['cancelled'] == true) return const SpeechWindowCancelled();
      final reason = SpeechWindowFailure.values.asNameMap()[answer['failure']];
      final system = technicalCause(answer['system']);
      final audio = _audioOf(answer['audio'], answer['times']);
      if (reason != null) {
        return SpeechWindowFailed(
          reason,
          cause: technicalCause(answer['cause']),
          system: system,
          audio: audio,
        );
      }
      final words = answer['words'];
      if (words is List) {
        return SpeechWindowWords(
          [
            for (final word in words)
              if (word is Map)
                if (word['text'] case final String text)
                  RecognisedWord(
                    text,
                    startMs: _number(word['startMs'])?.round(),
                    endMs: _number(word['endMs'])?.round(),
                    confidence: _number(word['confidence'])?.toDouble(),
                  ),
          ],
          system: system,
          audio: audio,
        );
      }
    }
    return const SpeechWindowFailed(
      SpeechWindowFailure.failed,
      cause: 'unknown-answer',
    );
  }

  static SpeechAudioFacts? _audioOf(Object? audio, Object? steps) {
    if (audio is! Map && steps is! Map) return null;
    final facts = audio is Map ? audio : const <Object?, Object?>{};
    final times = steps is Map ? steps : const <Object?, Object?>{};
    Duration? time(Object? value) {
      final ms = _number(value);
      return ms == null ? null : Duration(milliseconds: ms.round());
    }

    return SpeechAudioFacts(
      kind: SpeechAudioFacts.formatName(facts['kind']),
      codec: SpeechAudioFacts.formatName(facts['codec']),
      sampleRate: _number(facts['rate'])?.round(),
      channels: _number(facts['channels'])?.round(),
      read: time(facts['ms']),
      megabytes: _number(facts['megabytes'])?.round(),
      minutes: _number(facts['minutes'])?.round(),
      opened: time(facts['openMs']),
      waited: time(times['wait']),
      cut: time(times['cut']),
      recognised: time(times['recognise']),
    );
  }

  static num? _number(Object? value) =>
      value is num && value.isFinite ? value : null;
}

/// Whether this Android has what listening needs at all (Android 13 or later);
/// false where nobody answers. It asks the listener nothing.
Future<bool> listeningOffered([
  MethodChannel channel = const MethodChannel(listeningChannelName),
]) async {
  try {
    return await channel.invokeMethod<bool>('offered') ?? false;
  } on Object {
    return false;
  }
}
