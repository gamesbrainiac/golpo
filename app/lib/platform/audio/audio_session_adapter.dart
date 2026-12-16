import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:golpo/platform/audio/output_switcher.dart';
import 'package:golpo/platform/audio/spoken_audio_session.dart';
import 'package:golpo_core/golpo_core.dart';

/// golpo_core's [AudioSessionPort] over audio_session: the one owner of the
/// platform audio session. just_audio's own interruption and activation
/// handling is off (see `JustAudioPlayerPort`), so this adapter is where
/// interruptions and becoming-noisy signals come from, and where the session
/// is configured and activated; `AudioSessionController` decides what they
/// do.
///
/// **Laziness.** Nothing touches the platform until the first [prepare]
/// (the backend's first load) or [activate] (the first play). [configure]
/// before that only records the wanted settings.
///
/// **Configuration** ([spokenAudioSessionConfiguration]): a changed setting
/// is applied at once when the session exists. On iOS the category options
/// take effect immediately; on Android the focus gain type is used by the
/// next activation (the next play).
///
/// **Events** ([toAudioSessionEvent]): audio_session reports every iOS
/// interruption as beginning with type `unknown`; iOS interruptions are all
/// transient (calls, alarms, Siri, another app's audio) and their end says
/// whether resuming is allowed, so on iOS a beginning is reported as
/// [InterruptionKind.pause]. Android's types are kept (`unknown` is a
/// permanent focus loss).
final class AudioSessionAdapter implements AudioSessionPort {
  /// Creates the adapter. [ios] selects the iOS event mapping (default: the
  /// running platform); [session] is a seam for tests. While [switchGuard] is
  /// active (the listener chose another output in "Play on") a becoming-noisy
  /// signal is dropped: the route moved on purpose and playback continues.
  AudioSessionAdapter({
    bool? ios,
    Future<AudioSession> Function()? session,
    this.switchGuard,
  }) : _ios = ios ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS),
       _instance = session ?? (() => AudioSession.instance);

  /// The guard of deliberate output switches, if any.
  final DeliberateSwitchGuard? switchGuard;
  final bool _ios;
  final Future<AudioSession> Function() _instance;
  final _events = StreamController<AudioSessionEvent>.broadcast();

  AudioSessionSettings _wanted = const AudioSessionSettings();
  AudioSessionSettings? _applied;
  Future<AudioSession>? _session;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  @override
  Stream<AudioSessionEvent> get events => _events.stream;

  /// Opens and configures the session; for the backend's first load. Never
  /// throws (playback works with the platform defaults).
  Future<void> prepare() async {
    try {
      await _apply(await _ensure());
    } on Object catch (error) {
      debugPrint('Audio session not configured: $error');
    }
  }

  @override
  Future<void> configure(AudioSessionSettings settings) async {
    _wanted = settings;
    final session = _session;
    if (session == null) return;
    try {
      await _apply(await session);
    } on Object catch (error) {
      debugPrint('Audio session not reconfigured: $error');
    }
  }

  @override
  Future<bool> activate() async {
    try {
      final session = await _ensure();
      await _apply(session);
      final active = await session.setActive(true);
      if (!active) debugPrint('Audio session activation refused');
      return active;
    } on Object catch (error) {
      debugPrint('Audio session activation failed: $error');
      return false;
    }
  }

  Future<AudioSession> _ensure() {
    return _session ??= _open().catchError((Object error) {
      _session = null;
      throw error;
    });
  }

  Future<AudioSession> _open() async {
    final session = await _instance();
    _subscriptions
      ..add(
        session.interruptionEventStream.listen(
          (e) => _events.add(toAudioSessionEvent(e, ios: _ios)),
        ),
      )
      ..add(session.becomingNoisyEventStream.listen((_) => onBecomingNoisy()));
    return session;
  }

  /// Forwards a becoming-noisy signal unless a deliberate output switch is
  /// under way (see [switchGuard]).
  @visibleForTesting
  void onBecomingNoisy() {
    if (switchGuard?.active ?? false) return;
    _events.add(const BecomingNoisy());
  }

  Future<void> _apply(AudioSession session) async {
    final wanted = _wanted;
    if (_applied == wanted) return;
    await session.configure(
      spokenAudioSessionConfiguration(mixWithOthers: wanted.mixWithOthers),
    );
    _applied = wanted;
  }

  /// Stops forwarding events.
  Future<void> dispose() async {
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    await _events.close();
  }
}

/// The golpo_core event for audio_session's [event] (see
/// [AudioSessionAdapter] for the iOS rule).
AudioSessionEvent toAudioSessionEvent(
  AudioInterruptionEvent event, {
  required bool ios,
}) {
  final kind = switch (event.type) {
    AudioInterruptionType.pause => InterruptionKind.pause,
    AudioInterruptionType.duck => InterruptionKind.duck,
    AudioInterruptionType.unknown => InterruptionKind.unknown,
  };
  if (!event.begin) return InterruptionEnded(kind);
  return InterruptionBegan(
    ios && kind == InterruptionKind.unknown ? InterruptionKind.pause : kind,
  );
}
