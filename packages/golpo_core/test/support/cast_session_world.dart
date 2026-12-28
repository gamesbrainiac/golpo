/// A Cast session on a real engine, a fake phone player and a simulated
/// receiver (PLY-709). No Cast hardware is involved.
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import '../steps/playback_world.dart';
import '../steps/registry.dart';

/// The speaker of the scenarios.
const kitchen = RemoteDevice(id: 'kitchen', name: 'Kitchen');

/// Another speaker.
const den = RemoteDevice(id: 'den', name: 'Den');

/// Everything between the listener and the speaker.
final class CastWorld {
  /// Sets up a book of [files] in [playback]; nothing is cast.
  CastWorld(
    this.playback, {
    List<Duration> files = const [Duration(hours: 1)],
    double maxRate = 2,
    this.served,
    String extension = 'mp3',
  }) {
    receiver = SimulatedCastReceiver(
      playback.clock,
      maxRate: maxRate,
      // Served addresses end in a token, not in the file's name.
      defaultDuration: files.first,
      durations: {
        for (var i = 0; i < files.length; i++)
          '/books/${PlaybackWorld.bookId}/${i + 1}.$extension': files[i],
      },
    );
    playback
      ..wrapBackend = _wrap
      ..defineBook(files, extension: extension);
  }

  /// A world of its own, outside a scenario.
  factory CastWorld.standalone({
    List<Duration> files = const [Duration(hours: 1)],
    double maxRate = 2,
    RemoteMediaAddresses? served,
    String extension = 'mp3',
  }) => CastWorld(
    PlaybackWorld.of(ScenarioContext()),
    files: files,
    maxRate: maxRate,
    served: served,
    extension: extension,
  );

  /// The world of [ctx], made on first use.
  static CastWorld of(
    ScenarioContext ctx, {
    double maxRate = 2,
    String extension = 'mp3',
  }) =>
      (ctx.state['castWorld'] ??= CastWorld(
            PlaybackWorld.of(ctx),
            maxRate: maxRate,
            extension: extension,
          ))
          as CastWorld;

  /// The engine, its store and the clock.
  final PlaybackWorld playback;

  /// The addresses the session uses instead of [addresses] (the real file
  /// server), or null.
  final RemoteMediaAddresses? served;

  /// The speaker's side.
  late final SimulatedCastReceiver receiver;

  /// The Cast client, which finds both speakers.
  late final FakeCastClient client = FakeCastClient(receiver: receiver)
    ..addDevice(kitchen)
    ..addDevice(den);

  /// The addresses the receiver fetches files from.
  final addresses = FakeRemoteMediaAddresses();

  /// The phone's own outputs.
  final port = FakeLocalOutputPort(const [
    LocalOutput(
      id: 'speaker',
      route: OutputRoute.phoneSpeaker,
      isCurrent: true,
    ),
  ]);

  /// The engine's backend.
  late OutputAudioBackend output;

  /// The Cast session.
  late RemotePlaybackSession session;

  /// The picker's model.
  late DefaultOutputCoordinator coordinator;

  /// Pauses the book when an output is lost.
  late OutputLossController loss;

  /// Whether both the phone and the speaker ever sounded at once.
  bool overlapped = false;

  /// The states the engine showed.
  final List<PlaybackState> states = [];

  AudioBackend _wrap(FakeAudioBackend player) {
    void check(Object? _) {
      if (player.status.isSounding && receiver.isPlaying) overlapped = true;
    }

    output = OutputAudioBackend(player);
    session = RemotePlaybackSession(
      transport: client,
      output: output,
      addresses: served ?? addresses,
      clock: playback.clock,
    );
    player.statuses.listen(check);
    client.status.listen(check);
    return output;
  }

  /// The engine.
  PlaybackEngine get engine => playback.engine;

  /// The engine's state.
  PlaybackState get state => playback.state;

  /// The phone's player.
  FakeAudioBackend get phone => playback.backend;

  /// Starts the picker's model and the loss controller.
  Future<void> openPicker({
    OutputPlatform platform = OutputPlatform.android,
  }) async {
    coordinator = DefaultOutputCoordinator(
      platform: platform,
      local: port,
      session: session,
    );
    await coordinator.start();
    loss = OutputLossController(engine: engine, coordinator: coordinator)
      ..start();
    engine.states.listen(states.add);
  }

  /// Plays the book on the phone from [at].
  Future<void> playOnPhone([Duration at = Duration.zero]) async {
    await playback.seek(at);
    await playback.play();
    expect(phone.status.isSounding, isTrue);
  }

  /// Plays the book from [at] and moves it to Kitchen through the picker.
  Future<void> playOnKitchen([Duration at = Duration.zero]) async {
    await playOnPhone(at);
    await openPicker();
    expect(
      await coordinator.select('remote:kitchen'),
      OutputSwitchOutcome.moved,
    );
    await settle();
    expectOnKitchen(playing: true);
  }

  /// Lets everything under way finish without time passing.
  Future<void> settle() async {
    await pumpEventQueue();
    await session.idle;
    await pumpEventQueue();
  }

  /// Lets [by] pass in steps of 200 ms, as events would interleave with it.
  Future<void> advance(Duration by) async {
    const step = Duration(milliseconds: 200);
    for (var left = by; left > Duration.zero; left -= step) {
      playback.clock.advance(left < step ? left : step);
      await pumpEventQueue(times: 5);
    }
    await settle();
  }

  /// The book position the speaker is at.
  Duration get speakerPosition => state.timeline!.fromFilePosition(
    int.parse(receiver.url!.pathSegments.first),
    receiver.position,
  );

  /// Kitchen is the output, [playing] or paused, and the phone is silent.
  void expectOnKitchen({required bool playing}) {
    expect(session.state.phase, RemoteSessionPhase.active);
    expect(coordinator.current?.id, 'remote:kitchen');
    expect(receiver.isPlaying, playing);
    expect(
      state.status,
      playing ? PlaybackStatus.playing : PlaybackStatus.paused,
    );
    expect(phone.status.playing, isFalse);
    expect(overlapped, isFalse);
  }

  /// The phone is the output, paused about [at], and stays so.
  Future<void> expectPausedOnPhone(
    Duration at, {
    Duration within = const Duration(seconds: 1),
  }) async {
    expect(session.state.phase, RemoteSessionPhase.idle);
    expect(coordinator.current?.id, 'local:speaker');
    expect(state.status, PlaybackStatus.paused);
    expect((state.position - at).abs(), lessThanOrEqualTo(within));
    final position = state.position;
    await advance(const Duration(minutes: 1));
    expect(state.status, PlaybackStatus.paused);
    expect(state.position, position);
    expect(phone.status.playing, isFalse);
    expect(
      playback.state.timeline!.fromFilePosition(
        phone.currentIndex,
        phone.position,
      ),
      position,
    );
    final saved = await playback.store.load(PlaybackWorld.bookId);
    expect(saved!.positionMs, position.inMilliseconds);
    expect(overlapped, isFalse);
  }
}
