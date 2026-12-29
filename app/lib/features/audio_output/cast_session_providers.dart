import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/audio_output/play_on_providers.dart';
import 'package:golpo/features/player/playback_settings_controller.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/cast/channel_local_network_monitor.dart';
import 'package:golpo/platform/cast/linked_cast_media.dart';
import 'package:golpo/platform/documents/document_access_provider.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback_output_io.dart';

// The Cast session of the app (add-playback task 7.24). Android only: where
// the platform offers no Cast ([OutputPlatform.offersCast]) every provider
// here is null, and the engine drives the phone's player directly.
//
// Lifetime: playbackEngineProvider watches the session, so it lives as long
// as the engine and not as long as the picker.
//
// The phone and the speaker never sound together. Four things see to it: a
// move pauses the phone first (OutputAudioBackend), every end leaves the
// phone paused (RemotePlaybackSession), nothing that happens to the phone's
// own audio starts it (AudioSessionController.playsElsewhere), and after a
// restart the first sound waits until the speaker of the last run is silent
// (LeftoverSessionGuard).

/// The engine's backend where Cast is offered: the phone's player with the
/// way to a receiver around it. Null: the engine takes the player itself.
final outputAudioBackendProvider = Provider<OutputAudioBackend?>((ref) {
  if (!ref.watch(outputPlatformProvider).offersCast) return null;
  if (ref.watch(remoteTransportProvider) == null) return null;
  final local = ref.watch(audioBackendProvider);
  if (local is! UpdatableAudioBackend) return null;
  // audioBackendProvider disposes the player.
  final output = OutputAudioBackend(local, ownsLocal: false);
  ref.onDispose(() => unawaited(output.dispose()));
  return output;
});

/// The phone's address on Wi-Fi. The picker starts it. Tests override it with
/// a `FakeLocalNetworkMonitor`.
final localNetworkMonitorProvider = Provider<LocalNetworkMonitor>((ref) {
  final monitor = ChannelLocalNetworkMonitor();
  ref.onDispose(() => unawaited(monitor.dispose()));
  return monitor;
});

/// Where a receiver fetches the book: the local file server, which serves the
/// one file that plays, to that receiver's address only, under the token of
/// the session.
final remoteMediaAddressesProvider = Provider<RemoteMediaAddresses>((ref) {
  final network = ref.watch(localNetworkMonitorProvider);
  final client = ref.watch(castClientProvider);
  final documents = ref.watch(documentAccessProvider);
  final addresses = ServedMediaAddresses(
    server: LocalFileServer(network: network),
    network: network,
    receiverAddress: (device) async => client?.receiverAddress(device.id),
    mediaOf: (source) => castMediaOf(source, documents),
    formatsOf: (sources) => castFormatsOf(sources, documents),
  );
  ref.onDispose(() => unawaited(addresses.dispose()));
  return addresses;
});

/// The one Cast session, or null where there is no Cast.
final remotePlaybackSessionProvider = Provider<RemotePlaybackSession?>((ref) {
  final output = ref.watch(outputAudioBackendProvider);
  final transport = ref.watch(remoteTransportProvider);
  if (output == null || transport == null) return null;
  final session = RemotePlaybackSession(
    transport: transport,
    output: output,
    addresses: ref.watch(remoteMediaAddressesProvider),
    clock: ref.watch(playbackClockProvider),
  );
  ref.onDispose(() => unawaited(session.dispose()));
  return session;
});

/// The session's state now and after each change; idle where there is none.
final remoteSessionStateProvider =
    NotifierProvider<RemoteSessionStateNotifier, RemoteSessionState>(
      RemoteSessionStateNotifier.new,
    );

/// Follows [remotePlaybackSessionProvider].
class RemoteSessionStateNotifier extends Notifier<RemoteSessionState> {
  @override
  RemoteSessionState build() {
    final session = ref.watch(remotePlaybackSessionProvider);
    if (session == null) return const RemoteSessionState();
    final changes = session.changes.listen((next) => state = next);
    ref.onDispose(() => unawaited(changes.cancel()));
    return session.state;
  }
}

/// Keeps the phone silent until a speaker of an earlier run is; null where
/// there is no Cast. The engine starts it.
final leftoverSessionGuardProvider = Provider<LeftoverSessionGuard?>((ref) {
  if (!ref.watch(outputPlatformProvider).offersCast) return null;
  final client = ref.watch(castClientProvider);
  if (client == null) return null;
  final guard = LeftoverSessionGuard(
    client: client,
    clock: ref.watch(playbackClockProvider),
  );
  ref.onDispose(() => unawaited(guard.dispose()));
  return guard;
});

/// What the engine asks before a sound: whether the output may play. On a
/// receiver the phone's audio session stays untouched (another app may play on
/// the phone); on the phone the speaker of an earlier run must be silent and
/// [phone] must get the audio focus.
Future<bool> Function()? activationFor(
  RemotePlaybackSession? session,
  LeftoverSessionGuard? guard,
  Future<bool> Function()? phone,
) {
  if (session == null && guard == null) return phone;
  return () async {
    if (session?.state.isRemote ?? false) return true;
    if (guard != null && !await guard.maySound()) return false;
    return await phone?.call() ?? true;
  };
}

/// The route of the receiver while it is the output, else null.
OutputRoute? remoteRouteOf(RemoteSessionState state) => state.isRemote
    ? OutputRoute(kind: OutputKind.cast, name: state.device?.name)
    : null;

/// The route source with the receiver on top: while a session plays the route
/// is the receiver, whatever the phone's own outputs do.
final class SessionRouteSource implements OutputRouteSource {
  /// Creates a source over the platform's [local] one, which may be missing.
  SessionRouteSource(this.local, this.session);

  /// The phone's outputs.
  final OutputRouteSource? local;

  /// The Cast session.
  final RemotePlaybackSession session;

  @override
  Future<OutputRoute> current() async =>
      remoteRouteOf(session.state) ??
      await local?.current() ??
      OutputRoute.phoneSpeaker;

  @override
  Stream<OutputRoute> get changes => Stream.multi((out) {
    OutputRoute? last = remoteRouteOf(session.state);
    void add(OutputRoute route) {
      if (route == last || out.isClosed) return;
      last = route;
      out.add(route);
    }

    final subscriptions = <StreamSubscription<Object?>>[
      if (local case final local?)
        local.changes.listen((route) {
          if (!session.state.isRemote) add(route);
        }),
      session.changes.listen((state) async {
        final remote = remoteRouteOf(state);
        if (remote != null) return add(remote);
        if (last?.kind != OutputKind.cast) return;
        final route = await current();
        if (!session.state.isRemote) add(route);
      }),
    ];
    out.onCancel = () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    };
  }, isBroadcast: true);
}

/// [engine]'s states with the speed the output really plays at, so everything
/// that shows a speed or a remaining time is right on a speaker that does not
/// go as fast as the listener chose.
Stream<PlaybackState> heardStates(
  PlaybackEngine engine,
  RemotePlaybackSession session,
) => Stream.multi((out) {
  void add() => out.add(heardState(engine.state, session.state));
  final states = engine.states.listen(
    (state) => out.add(heardState(state, session.state)),
    onError: out.addError,
    onDone: out.close,
  );
  var speed = session.state.shownSpeed(engine.state.speed);
  final changes = session.changes.listen((state) {
    final next = state.shownSpeed(engine.state.speed);
    if (next == speed) return;
    speed = next;
    add();
  });
  out.onCancel = () async {
    await states.cancel();
    await changes.cancel();
  };
});

/// [state] with the speed that is heard; [state] itself on the phone.
PlaybackState heardState(PlaybackState state, RemoteSessionState session) {
  final speed = session.shownSpeed(state.speed);
  return speed == state.speed
      ? state
      : state.copyWith(speed: speed, error: state.error);
}

/// The note beside the speed control ("Limited by this device"), or null.
final speedNoteProvider = Provider<String?>((ref) {
  final session = ref.watch(remoteSessionStateProvider);
  if (!session.isRemote) return null;
  // The chosen speed changes with the engine's states.
  ref.watch(playbackStateProvider);
  final engine = ref.watch(playbackEngineProvider).value;
  return engine == null ? null : session.speedNote(engine.state.speed);
});

/// The picker's note "Boost unavailable on this output" while a receiver
/// plays and volume boost is on, or null.
final boostNoteProvider = Provider<String?>((ref) {
  final session = ref.watch(remoteSessionStateProvider);
  if (!session.isRemote) return null;
  // The engine knows whether boost is on and says when that changes.
  ref.watch(playbackSettingsChangesProvider);
  final engine = ref.watch(playbackEngineProvider).value;
  return engine == null ? null : session.boostNote(boostOn: engine.volumeBoost);
});

/// Something the player says about the speaker.
final class CastNotice {
  /// Creates a notice.
  const CastNotice(this.text, {this.canDismiss = true});

  /// The words. They name the speaker and hold no address.
  final String text;

  /// False while it describes what goes on now ("Reconnecting").
  final bool canDismiss;

  /// Shown when a speaker of an earlier run could not be reached.
  static const leftover = CastNotice(
    'The speaker you used last may still be playing this book. '
    'Press play again to play on this phone.',
  );

  @override
  bool operator ==(Object other) =>
      other is CastNotice &&
      other.text == text &&
      other.canDismiss == canDismiss;

  @override
  int get hashCode => Object.hash(text, canDismiss);
}

/// The notice now, or null: what goes on with the connection, why the last
/// session ended (until it is dismissed or the book plays again), or why a
/// play was held back.
final castNoticeProvider = NotifierProvider<CastNoticeNotifier, CastNotice?>(
  CastNoticeNotifier.new,
);

/// Follows the session, the guard and the engine.
class CastNoticeNotifier extends Notifier<CastNotice?> {
  bool _endSeen = false;

  @override
  CastNotice? build() {
    final guard = ref.watch(leftoverSessionGuardProvider);
    if (guard != null) {
      final changes = guard.changes.listen((_) => state = _now());
      ref.onDispose(() => unawaited(changes.cancel()));
    }
    ref.listen(remoteSessionStateProvider, (before, next) {
      if (next.lastEnd != before?.lastEnd) _endSeen = false;
      state = _now();
    });
    ref.listen(playbackStateProvider, (before, next) {
      final started =
          (next.value?.isPlaying ?? false) &&
          !(before?.value?.isPlaying ?? false);
      if (!started || ref.read(remoteSessionStateProvider).lastEnd == null) {
        return;
      }
      _endSeen = true;
      state = _now();
    });
    return _now();
  }

  CastNotice? _now() {
    final session = ref.read(remoteSessionStateProvider);
    final status = session.statusText;
    if (status != null) return CastNotice(status, canDismiss: false);
    if (ref.read(leftoverSessionGuardProvider)?.blocked ?? false) {
      return CastNotice.leftover;
    }
    final end = _endSeen ? null : session.lastEnd?.message;
    return end == null ? null : CastNotice(end);
  }

  /// The listener read it.
  void dismiss() {
    _endSeen = true;
    ref.read(leftoverSessionGuardProvider)?.dismiss();
    state = _now();
  }
}
