// The iOS player for linked files (LIB-231): when access to them begins and
// ends. What the Swift side does with it: app/ios/RunnerTests/LinkedDocuments.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/platform/audio/audio_player_port.dart';
import 'package:golpo/platform/audio/just_audio_backend.dart';
import 'package:golpo/platform/audio/linked_files_player.dart';
import 'package:golpo/platform/documents/method_channel_document_access.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:just_audio/just_audio.dart' show PlayerInterruptedException;

import 'fake_player_port.dart';

const _one = 'bookmark:0f8fad5b-d9cb-469f-a165-70867728950e';
const _two = 'bookmark:7c9e6679-7425-40de-944b-e07fc1f90ae7/02.mp3';
const _copied = '/books/x/a.mp3';

/// Files by address; counts what is held, and fails on a second release.
final class _Files implements LinkedPlaybackFiles {
  final Map<String, String?> paths = {_one: '/files/1.mp3', _two: '/files/2'};
  final Set<int> held = {};
  final List<List<String>> asked = [];
  Completer<void>? wait;
  Object? error;
  int _next = 1;

  @override
  Future<HeldFiles> hold(List<String> addresses) async {
    asked.add(addresses);
    if (error case final e?) throw e;
    final handle = _next++;
    held.add(handle);
    await wait?.future;
    return HeldFiles(handle, [for (final a in addresses) paths[a]]);
  }

  @override
  Future<void> release(int handle) async =>
      expect(held.remove(handle), isTrue, reason: 'released once');
}

void main() {
  late _Files files;
  late FakePlayerPort real;
  late LinkedFilesPlayer player;
  late FakeClock clock;

  setUp(() {
    files = _Files();
    clock = FakeClock();
    real = FakePlayerPort(clock, broken: {'/files/broken.mp3', _two});
    player = LinkedFilesPlayer(real, files: files);
  });

  Future<Duration?> load(List<String> paths) =>
      player.setSources(paths, initialIndex: 0, initialPosition: Duration.zero);

  test('the player gets the files, and access lasts until it stops', () async {
    await load([_one, _copied, _two]);
    expect(files.asked, [
      [_one, _two],
    ]);
    expect(real.calls.last, startsWith('setSources([/files/1.mp3, $_copied, '));
    player.play();
    await player.seek(const Duration(seconds: 1), index: 2);
    await player.pause();
    expect(files.held, {1});
    await player.stop();
    expect(files.held, isEmpty);
    await player.stop();
    await player.dispose();
  });

  test('the old access ends only when the next list is loaded', () async {
    await load([_one]);
    final loading = real.holdLoads = Completer();
    final next = load([_copied]);
    await pumpEventQueue();
    expect(files.held, {1}, reason: 'the player may still read the old file');
    loading.complete();
    await next;
    expect(files.held, isEmpty);
  });

  test('a list without linked files asks for nothing', () async {
    await load([_copied]);
    await player.addSources(['/books/x/b.mp3']);
    await player.replaceSourceAt(1, '/books/x/c.mp3');
    expect(files.asked, isEmpty);
  });

  test('a load that fails gives its access back', () async {
    files.paths[_one] = '/files/broken.mp3';
    await expectLater(load([_one]), throwsA(anything));
    expect(files.held, isEmpty);
  });

  test('replaced or stopped while the files are looked for: given back, and '
      'the player never sees them', () async {
    for (final end in [
      () => load([_copied]),
      player.stop,
      player.dispose,
    ]) {
      files.wait = Completer();
      final first = load([_one]);
      final failed = expectLater(
        first,
        throwsA(isA<PlayerInterruptedException>()),
      );
      await pumpEventQueue();
      expect(files.held, hasLength(1));
      await end();
      files.wait!.complete();
      await failed;
      expect(files.held, isEmpty);
    }
    expect(real.calls.where((c) => c.contains('/files/')), isEmpty);
  });

  test('stopped while the player loads: given back once', () async {
    real.holdLoads = Completer();
    final loading = expectLater(load([_one]), throwsA(anything));
    await pumpEventQueue();
    await player.stop();
    expect(files.held, isEmpty);
    unawaited(load([_copied]).then((_) {}));
    real.holdLoads!.complete();
    await loading;
    expect(files.held, isEmpty);
  });

  test('play while the files are looked for waits, so the old book does not '
      'sound', () async {
    await load([_copied]);
    player.play();
    files.wait = Completer();
    final next = load([_one]);
    await pumpEventQueue();
    expect(real.playing, isFalse);
    expect(player.playing, isTrue);
    await player.pause();
    expect(player.playing, isFalse);
    player.play();
    expect(real.playing, isFalse);
    files.wait!.complete();
    await next;
    expect(real.playing, isTrue);
    await player.pause();
    expect(player.playing, isFalse);
  });

  test('added and replaced files are held with the list', () async {
    await load([_copied, '/books/x/b.mp3']);
    await player.addSources([_one]);
    await player.replaceSourceAt(1, _one);
    expect(real.calls.last, 'replaceSourceAt(1, /files/1.mp3)');
    expect(files.held, {1, 2});
    files.wait = Completer();
    final late = player.addSources([_one]);
    await pumpEventQueue();
    await player.stop();
    files.wait!.complete();
    await late;
    expect(files.held, isEmpty);
    expect(real.calls.last, 'stop');
  });

  test(
    'a file that is gone fails as a missing file, without its name',
    () async {
      files.paths[_two] = null;
      final backend = JustAudioBackend(
        supportsBoost: false,
        createPlayer: () => player,
        configureSession: () async {},
        clock: clock,
      );
      addTearDown(backend.dispose);
      final errors = <BackendError>[];
      backend.errors.listen(errors.add);
      await backend.load(const [BackendSource(_one), BackendSource(_two)]);
      expect(errors, isEmpty);
      await backend.load(const [
        BackendSource(_one),
        BackendSource(_two),
      ], index: 1);
      expect(errors.single.kind, BackendErrorKind.fileMissing);
      expect(errors.single.fileIndex, 1);
      expect(errors.single.message, '(0)');
      expect(files.held, isEmpty);
    },
  );

  test('without an answer from the Swift side the file is missing', () async {
    files.error = MissingPluginException();
    await expectLater(load([_two]), throwsA(anything));
    expect(files.held, isEmpty);
  });

  test('the channel: hold and close', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(documentsChannelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add('${call.method} ${call.arguments}');
      return call.method == 'close'
          ? null
          : {
              'handle': 7,
              'files': [
                {'path': '/files/1.mp3'},
                {'error': 'notDownloaded'},
              ],
            };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    const swift = ChannelLinkedPlaybackFiles();
    final held = await swift.hold([_one, _two]);
    expect(held.paths, ['/files/1.mp3', null]);
    await swift.release(held.handle);
    expect(calls, ['hold {uris: [$_one, $_two]}', 'close {handle: 7}']);
  });

  test('only an iPhone gets this player', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(platformAudioPlayer(), isA<LinkedFilesPlayer>());
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(platformAudioPlayer(), isA<JustAudioPlayerPort>());
  });
}
