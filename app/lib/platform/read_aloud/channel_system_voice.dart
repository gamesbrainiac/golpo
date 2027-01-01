/// golpo_core's [SystemVoice] over a channel: `TextToSpeech` on Android,
/// `AVSpeechSynthesizer` on iOS (add-book-summaries task 4.1).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo_core/golpo_core.dart';

/// The channel `ReadAloudChannel.kt` and `ReadAloudChannel.swift` answer on.
const readAloudChannelName = 'me.nafiulis.golpo/read_aloud';

/// See the library comment.
///
/// - `speak({id, language, pieces})` answers when it is over, with a
///   [VoiceOutcome] name. It ends the reading before it.
/// - `stop({id})` ends that reading; another id does nothing.
///
/// Where nobody answers the voice has failed. A platform error could carry a
/// piece of the text, so only its type is logged.
final class ChannelSystemVoice implements SystemVoice {
  /// [channel] is a seam for tests.
  ChannelSystemVoice({
    this._channel = const MethodChannel(readAloudChannelName),
  });

  final MethodChannel _channel;

  /// Shared, so that no adapter stops the reading of another.
  static int _lastId = 0;
  int? _running;

  @override
  Future<VoiceOutcome> speak(
    List<String> pieces, {
    required String language,
  }) async {
    final id = _running = ++_lastId;
    try {
      final end = await _channel.invokeMethod<String>('speak', {
        'id': id,
        'language': language,
        'pieces': pieces,
      });
      return VoiceOutcome.values.asNameMap()[end] ?? VoiceOutcome.failed;
    } on Object catch (error) {
      debugPrint('Read aloud: ${error.runtimeType}');
      return VoiceOutcome.failed;
    } finally {
      if (_running == id) _running = null;
    }
  }

  @override
  Future<void> stop() async {
    final id = _running;
    if (id == null) return;
    _running = null;
    try {
      await _channel.invokeMethod<void>('stop', {'id': id});
    } on Object catch (error) {
      debugPrint('Read aloud, stop: ${error.runtimeType}');
    }
  }
}

/// The voice of the system; tests give one that says nothing.
final systemVoiceProvider = Provider<SystemVoice>(
  (ref) => ChannelSystemVoice(),
);
