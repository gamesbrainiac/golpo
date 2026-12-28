@Tags(['audio-output'])
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/audio_output/cast_session_providers.dart';
import 'package:golpo/features/audio_output/output_route_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/cast/linked_cast_media.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';

import '../../support/library_harness.dart';
import '../../support/play_on_harness.dart';
import '../../support/player_harness.dart';

/// The Cast session under the app's own providers (task 7.24), against the
/// simulated receiver.
class _World {
  _World(this.container, this.port) {
    void check(Object? _) {
      if (testPlayer.backend.status.isSounding &&
          testPlayer.speaker.isPlaying) {
        overlapped = true;
      }
    }

    testPlayer.backend.statuses.listen(check);
    testPlayer.cast.status.listen(check);
  }

  static Future<_World> create() async {
    final port = FakeAudioSessionPort();
    final container = ProviderContainer(
      overrides: [
        ...libraryOverrides(),
        audioSessionPortProvider.overrideWithValue(port),
      ],
    );
    addTearDown(container.dispose);
    return _World(container, port);
  }

  final ProviderContainer container;
  final FakeAudioSessionPort port;

  /// Whether the phone and the speaker ever sounded at once.
  bool overlapped = false;

  RemotePlaybackSession get session =>
      container.read(remotePlaybackSessionProvider)!;
  PlaybackEngine get engine =>
      container.read(playbackEngineProvider).requireValue;
  bool get phoneSounds => testPlayer.backend.status.isSounding;
  bool get speakerSounds => testPlayer.speaker.isPlaying;

  Future<void> advance(int seconds) async {
    for (var i = 0; i < seconds; i++) {
      testPlayer.clock.advance(const Duration(seconds: 1));
      await pumpEventQueue();
    }
  }

  Future<void> play() async {
    final book = await testLibrary.addBook('Dune');
    await container.read(playBookProvider)(book.id);
    await pumpEventQueue();
  }

  Future<void> cast() async {
    testPlayer.cast.addDevice(kitchen);
    expect(await session.start(kitchen.id), RemoteStartOutcome.started);
    await pumpEventQueue();
    expect(speakerSounds, isTrue);
    expect(phoneSounds, isFalse);
  }
}

typedef _OpenC = Int Function(Pointer<Uint8>, Int);
typedef _OpenDart = int Function(Pointer<Uint8>, int);

int _openFd(String path) {
  final libc = DynamicLibrary.process();
  final open = libc.lookupFunction<_OpenC, _OpenDart>('open');
  final bytes = [...path.codeUnits, 0];
  final text = LibcFdSyscalls.instance.allocate(bytes.length);
  text.asTypedList(bytes.length).setAll(0, bytes);
  final fd = open(text, 0);
  LibcFdSyscalls.instance.free(text);
  expect(fd, greaterThanOrEqualTo(0));
  return fd;
}

/// Opens every document as [file].
final class _OneDocument extends FakeDocumentAccess {
  _OneDocument(this.file);

  final File file;
  final closed = <int>[];

  @override
  Future<OpenedDocument> open(String uri) async => OpenedDocument(
    handle: 7,
    fd: _openFd(file.path),
    sizeBytes: file.lengthSync(),
  );

  @override
  Future<void> close(int handle) async => closed.add(handle);
}

Future<({int status, String body})> _get(Uri uri) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(uri)).close();
    return (
      status: response.statusCode,
      body: await response.transform(const SystemEncoding().decoder).join(),
    );
  } finally {
    client.close(force: true);
  }
}

void main() {
  test('on iOS there is no session and the engine drives the player '
      'itself', () async {
    testPlayer
      ..platform = OutputPlatform.ios
      ..castDiscovery = testPlayer.cast;
    final w = await _World.create();
    await w.play();
    expect(w.container.read(outputAudioBackendProvider), isNull);
    expect(w.container.read(remotePlaybackSessionProvider), isNull);
    expect(w.container.read(leftoverSessionGuardProvider), isNull);
    expect(w.phoneSounds, isTrue);
    expect(testPlayer.cast.calls, isEmpty);
  });

  test('the session lives as long as the engine and stops the speaker with '
      'it', () async {
    final w = await _World.create();
    await w.play();
    await w.cast();
    w.container.dispose();
    await pumpEventQueue();
    expect(w.speakerSounds, isFalse);
    expect(w.phoneSounds, isFalse);
    expect(w.overlapped, isFalse);
  });

  test(
    'phone and speaker never sound together: connect and disconnect',
    () async {
      final w = await _World.create();
      await w.play();
      await w.advance(5);
      await w.cast();
      await w.advance(5);
      await w.session.end();
      await w.advance(5);
      expect(w.speakerSounds, isFalse);
      expect(w.phoneSounds, isFalse, reason: 'back on the phone, paused');
      expect(w.engine.state.position.inSeconds, closeTo(10, 1));
      await w.engine.play();
      await w.advance(1);
      expect(w.phoneSounds, isTrue);
      expect(w.overlapped, isFalse);
    },
  );

  test('phone and speaker never sound together: a lost network', () async {
    final w = await _World.create();
    await w.play();
    await w.cast();
    testPlayer.cast.dropConnection();
    await w.advance(10);
    expect(w.phoneSounds, isFalse);
    testPlayer.cast.restoreConnection();
    await w.advance(5);
    expect(w.phoneSounds, isFalse);
    expect(w.speakerSounds, isTrue);

    testPlayer.cast.dropConnection();
    await w.advance(40);
    expect(
      w.container.read(remoteSessionStateProvider).lastEnd?.reason,
      RemoteSessionEndReason.unreachable,
    );
    // The speaker cannot be told; the phone stays silent by itself.
    await w.advance(60);
    expect(w.phoneSounds, isFalse);
    expect(w.overlapped, isFalse);
  });

  group('after a restart with the speaker still playing', () {
    Future<_World> restarted(CastLeftover found) async {
      testPlayer.castDiscovery = testPlayer.cast;
      testPlayer.cast.leftover = found;
      // What the run before left behind.
      testPlayer.speaker
        ..load(Uri.parse('http://phone.test/old.mp3'), Duration.zero)
        ..play();
      return _World.create();
    }

    test('the phone waits until the speaker is silent', () async {
      final w = await restarted(CastLeftover.ended);
      final gate = Completer<void>();
      testPlayer.cast.leftoverGate = gate.future;
      final playing = w.play();
      await w.advance(3);
      expect(testPlayer.cast.calls, ['endLeftover']);
      expect(w.speakerSounds, isTrue);
      expect(w.phoneSounds, isFalse, reason: 'waits');
      expect(w.port.activations, 0);
      gate.complete();
      await playing;
      await w.advance(1);
      expect(w.speakerSounds, isFalse);
      expect(w.phoneSounds, isTrue);
      expect(w.overlapped, isFalse);
      expect(w.session.state.isRemote, isFalse, reason: 'not picked up');
    });

    test('an unreachable speaker keeps the phone silent until play is '
        'pressed again', () async {
      final w = await restarted(CastLeftover.unconfirmed);
      final notices = w.container.listen(castNoticeProvider, (_, _) {});
      await w.play();
      expect(w.phoneSounds, isFalse);
      expect(w.overlapped, isFalse);
      expect(notices.read(), CastNotice.leftover);
      testPlayer.speaker.stop();
      await w.engine.play();
      await w.advance(1);
      expect(w.phoneSounds, isTrue);
      expect(notices.read(), isNull);
    });
  });

  test("the phone's headphones, calls and other apps do not touch the "
      'speaker', () async {
    final w = await _World.create();
    await w.play();
    await w.cast();
    final activations = w.port.activations;
    Future<void> happens(void Function() event) async {
      event();
      await w.advance(1);
      expect(w.speakerSounds, isTrue);
      expect(w.phoneSounds, isFalse);
    }

    await happens(w.port.disconnectOutput);
    await happens(() => w.port.beginInterruption(InterruptionKind.pause));
    await happens(() => w.port.endInterruption(InterruptionKind.pause));
    await happens(w.port.otherAppTakesFocus);

    // A pause of the listener stays one after a call.
    await w.engine.pause();
    w.port
      ..beginInterruption(InterruptionKind.pause)
      ..endInterruption(InterruptionKind.pause);
    await w.advance(1);
    expect(w.speakerSounds, isFalse);

    // Playing on the speaker does not take the phone's audio from others.
    await w.engine.play();
    await w.advance(1);
    expect(w.speakerSounds, isTrue);
    expect(w.port.activations, activations);
    expect(w.port.otherAudioPlaying, isTrue);
  });

  test('a call that paused the phone before the move does not start the '
      'speaker', () async {
    final w = await _World.create();
    await w.play();
    w.port.beginInterruption(InterruptionKind.pause);
    await w.advance(1);
    testPlayer.cast.addDevice(kitchen);
    await w.session.start(kitchen.id);
    w.port.endInterruption(InterruptionKind.pause);
    await w.advance(1);
    expect(w.speakerSounds, isFalse);
    expect(w.phoneSounds, isFalse);
  });

  test('the states carry the speed that is heard; the engine keeps the '
      'choice', () async {
    final w = await _World.create();
    final states = w.container.listen(playbackStateProvider, (_, _) {});
    await w.play();
    await w.engine.setSpeed(3);
    await w.advance(1);
    expect(states.read().value!.speed, 3);
    await w.cast();
    expect(states.read().value!.speed, 2);
    expect(w.container.read(speedNoteProvider), 'Limited by this device');
    expect(w.engine.state.speed, 3);
    await w.session.end();
    await pumpEventQueue();
    expect(states.read().value!.speed, 3);
    expect(w.container.read(speedNoteProvider), isNull);
  });

  test('the output route is the speaker while it plays', () async {
    final w = await _World.create();
    final route = w.container.listen(outputRouteProvider, (_, _) {});
    await w.play();
    expect(route.read().value, OutputRoute.phoneSpeaker);
    await w.cast();
    expect(
      route.read().value,
      const OutputRoute(kind: OutputKind.cast, name: 'Kitchen'),
    );
    await w.session.end();
    await pumpEventQueue();
    expect(route.read().value, OutputRoute.phoneSpeaker);
  });

  group('the real file server', () {
    late Directory dir;
    final logs = <String>[];

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('golpo_cast_app_');
      final print = debugPrint;
      logs.clear();
      debugPrint = (message, {wrapWidth}) => logs.add('$message');
      addTearDown(() async {
        debugPrint = print;
        await dir.delete(recursive: true);
      });
    });

    test("gives the speaker's address the playing file only, under the "
        'token', () async {
      testPlayer
        ..realFileServer = true
        ..castDiscovery = testPlayer.cast;
      final files = [
        for (final n in ['1', '2'])
          await File('${dir.path}/$n.mp3').writeAsString('file $n'),
      ];
      final w = await _World.create();
      final addresses = w.container.read(remoteMediaAddressesProvider);
      final sources = [for (final f in files) BackendSource(f.path)];
      final url = await addresses.addressOf(kitchen, sources, 0);
      expect(await _get(url), (status: 200, body: 'file 1'));
      final token = url.pathSegments[1];
      expect(token.length, greaterThanOrEqualTo(22));
      final other = url.replace(pathSegments: ['s', token, '1']);
      expect((await _get(other)).status, 404, reason: 'the other file');
      final guessed = url.replace(pathSegments: ['s', 'x' * token.length, '0']);
      expect((await _get(guessed)).status, 404);
      expect(logs.where((l) => l.contains(token)), isEmpty);
      await addresses.close();
      await expectLater(_get(url), throwsA(isA<IOException>()));

      // Without the speaker's address nothing is served to anybody.
      testPlayer.cast.address = null;
      await expectLater(
        addresses.addressOf(kitchen, sources, 0),
        throwsA(isA<CastServingUnavailable>()),
      );
      // Nobody else than the speaker: this host is not 192.168.7.7.
      testPlayer.cast.address = '192.168.7.7';
      final foreign = await addresses.addressOf(kitchen, sources, 0);
      expect((await _get(foreign)).status, 404);
      await addresses.close();
    });

    test(
      'reads a linked book through its document and gives it back',
      () async {
        final file = await File('${dir.path}/a.mp3')
            .writeAsString('0123456789');
        final documents = _OneDocument(file);
        const location = 'content://docs/document/primary%3ABooks%2Fa.mp3';
        final media = await castMediaOf(
          const BackendSource(location),
          documents,
        ) as CastDecryptedMedia;
        expect(
          CastReceiverFormats.defaultMediaReceiver.contentTypeOf(
            media.fileName,
          ),
          'audio/mpeg',
        );
        expect(media.source.length, 10);
        final bytes = await media.source.read(3, 7).expand((b) => b).toList();
        expect(String.fromCharCodes(bytes), '3456');
        await media.source.close();
        expect(documents.closed, [7]);
      },
    );
  });
}
