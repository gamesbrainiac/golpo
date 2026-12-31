// Unit tests of the audio_service handler (PLY-203): what it publishes to
// the platform (MediaItem, PlaybackState) for each engine state and platform,
// and which engine command each platform action runs. The engine is the real
// golpo_core engine on the core fakes; no platform channel is involved.
import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as svc;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/recap/recap_providers.dart';
import 'package:golpo/features/player/recap/recap_reading.dart';
import 'package:golpo/platform/audio/audio_service_setup.dart';
import 'package:golpo/platform/audio/default_artwork.dart';
import 'package:golpo/platform/audio/golpo_audio_handler.dart';
import 'package:golpo/platform/read_aloud/channel_system_voice.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

Duration _s(int s) => Duration(seconds: s);
Duration _m(int m) => Duration(minutes: m);
const _window = Duration(milliseconds: 400);

const _chaptered = 'chaptered'; // one 30:00 file, three 10:00 chapters
const _plain = 'plain'; // one 1:00:00 file, no chapters
const _broken = 'broken'; // two 10:00 files, the second missing
const _cover = '/storage/Covers/chaptered.jpg';
final _default = Uri.file('/support/media/default_artwork_v1.png');

PlayableBook _book(
  String id, {
  int files = 1,
  Duration length = const Duration(hours: 1),
  List<PlayableChapter> chapters = const [],
  String? cover,
}) => PlayableBook(
  id: id,
  title: 'Title $id',
  author: 'Author $id',
  coverLocation: cover,
  files: [
    for (var i = 0; i < files; i++)
      PlayableFile(
        index: i,
        location: '/books/$id/${i + 1}.mp3',
        duration: length,
      ),
  ],
  chapters: chapters,
);

final class _Rig {
  _Rig({
    MediaSessionPlatform platform = MediaSessionPlatform.android,
    Set<String> existingCovers = const {_cover},
  }) {
    source
      ..add(
        _book(
          _chaptered,
          length: _m(30),
          cover: _cover,
          chapters: [
            for (var i = 0; i < 3; i++)
              PlayableChapter(
                index: i,
                title: 'Chapter ${i + 1}',
                start: _m(10 * i),
                end: _m(10 * (i + 1)),
              ),
          ],
        ),
      )
      ..add(_book(_plain))
      ..add(_book(_broken, files: 2, length: _m(10)));
    backend = FakeAudioBackend(
      clock,
      durations: {
        '/books/$_chaptered/1.mp3': _m(30),
        '/books/$_plain/1.mp3': const Duration(hours: 1),
      },
      missingLocations: {'/books/$_broken/2.mp3'},
    );
    engine = PlaybackEngine(
      backend: backend,
      store: store,
      source: source,
      clock: clock,
      // Books here end without a next book starting (auto-play is off).
      settings: InMemoryPlaybackSettingsStore()..setAutoPlayNext(on: false),
    );
    handler = GolpoAudioHandler(
      platform: platform,
      defaultArtwork: _default,
      clock: clock,
      coverExists: existingCovers.contains,
    );
    handler.playbackState.listen(states.add);
  }

  final clock = FakeClock();
  final source = FakeBookSource();
  late final store = FakePlaybackStore(clock, {
    _chaptered: _m(30).inMilliseconds,
    _plain: const Duration(hours: 1).inMilliseconds,
    _broken: _m(20).inMilliseconds,
  });
  late final FakeAudioBackend backend;
  late final PlaybackEngine engine;
  late final GolpoAudioHandler handler;
  final List<svc.PlaybackState> states = [];

  svc.PlaybackState get state => handler.playbackState.value;
  svc.MediaItem? get item => handler.mediaItem.value;
  List<svc.MediaAction> get actions => [
    for (final c in state.controls) c.action,
  ];

  Future<void> load(String id, {Duration? at}) async {
    await handler.attach(engine);
    await engine.load(id);
    if (at != null) await engine.seek(at);
    await pumpEventQueue();
  }

  Future<void> play(String id, {Duration at = Duration.zero}) async {
    await load(id, at: at);
    await handler.play();
    await pumpEventQueue();
  }

  Future<void> advance(Duration by) async {
    final end = clock.now().add(by);
    while (clock.now().isBefore(end)) {
      final step = end.difference(clock.now());
      clock.advance(step < _s(1) ? step : _s(1));
      await pumpEventQueue(times: 2);
    }
  }

  Future<void> dispose() async {
    await handler.detach();
    await engine.dispose();
  }
}

void main() {
  late _Rig rig;
  tearDown(() => rig.dispose());

  group('platform actions run engine commands', () {
    test('play and pause', () async {
      rig = _Rig();
      await rig.load(_plain);
      await rig.handler.play();
      expect(rig.engine.state.status, PlaybackStatus.playing);
      await rig.handler.pause();
      expect(rig.engine.state.status, PlaybackStatus.paused);
    });

    test('a media button click toggles through the same commands', () async {
      rig = _Rig();
      await rig.play(_plain);
      final first = rig.handler.click();
      rig.clock.advance(_window);
      await first;
      expect(rig.engine.state.status, PlaybackStatus.paused);
      final second = rig.handler.click();
      rig.clock.advance(_window);
      await second;
      await pumpEventQueue();
      expect(rig.engine.state.status, PlaybackStatus.playing);
    });

    test('two clicks inside the window are next chapter', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(12));
      final first = rig.handler.click();
      rig.clock.advance(const Duration(milliseconds: 399));
      final second = rig.handler.click();
      rig.clock.advance(_window);
      await Future.wait([first, second]);
      expect(rig.engine.state.position, _m(20));
      expect(rig.engine.state.status, PlaybackStatus.playing);
    });

    test('next and previous buttons are chapter commands', () async {
      rig = _Rig();
      await rig.load(_chaptered, at: _m(12));
      await rig.handler.click(svc.MediaButton.next);
      expect(rig.engine.state.position, _m(20));
      await rig.handler.click(svc.MediaButton.previous);
      expect(rig.engine.state.position, _m(10));
    });

    test('play with no book loaded starts the last played book', () async {
      rig = _Rig();
      await rig.handler.attach(rig.engine);
      var opened = 0;
      rig.handler.openLastPlayed = () async {
        opened++;
        await rig.engine.load(_plain);
        await rig.engine.play();
      };
      await rig.handler.play();
      expect(opened, 1);
      expect(rig.engine.state.status, PlaybackStatus.playing);
    });

    test('a click without an attached engine is ignored', () async {
      rig = _Rig();
      await rig.handler.click();
      await rig.handler.click(svc.MediaButton.next);
      expect(rig.engine.state.status, PlaybackStatus.idle);
    });

    test('seek is relative to the current chapter', () async {
      rig = _Rig();
      await rig.load(_chaptered, at: _m(12));
      await rig.handler.seek(_m(4));
      expect(rig.engine.state.position, _m(14));
    });

    test('seek covers the book when it has no chapters', () async {
      rig = _Rig();
      await rig.load(_plain);
      await rig.handler.seek(_m(42));
      expect(rig.engine.state.position, _m(42));
    });

    test('rewind and fast forward use the configured intervals', () async {
      rig = _Rig();
      await rig.load(_plain, at: _m(10));
      await rig.handler.fastForward();
      expect(rig.engine.state.position, _m(10) + _s(30));
      await rig.handler.rewind();
      expect(rig.engine.state.position, _m(10) + _s(15));
      await rig.engine.setSkipBackInterval(_s(20));
      await rig.engine.setSkipForwardInterval(_s(45));
      await rig.handler.fastForward();
      expect(rig.engine.state.position, _m(10) + _s(60));
      await rig.handler.rewind();
      expect(rig.engine.state.position, _m(10) + _s(40));
    });

    test('next and previous move chapters', () async {
      rig = _Rig();
      await rig.load(_chaptered, at: _m(12));
      await rig.handler.skipToNext();
      expect(rig.engine.state.position, _m(20));
      await rig.handler.skipToPrevious();
      expect(rig.engine.state.position, _m(10));
    });

    test('next and previous are ignored without chapters', () async {
      rig = _Rig();
      await rig.load(_plain, at: _m(12));
      await rig.handler.skipToNext();
      await rig.handler.skipToPrevious();
      expect(rig.engine.state.position, _m(12));
    });

    test('nothing happens before an engine is attached', () async {
      rig = _Rig();
      await rig.handler.play();
      await rig.handler.skipToNext();
      expect(rig.engine.state.status, PlaybackStatus.idle);
      expect(rig.item, isNull);
    });

    test('no browse tree for car head units', () async {
      rig = _Rig();
      // Nothing: Android Auto is deferred.
      final children = await rig.handler.getChildren(
        svc.AudioService.browsableRootId,
      );
      expect(children, isEmpty);
    });
  });

  group('published MediaItem', () {
    test('title, author, chapter, cover and chapter length', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(12));
      final item = rig.item!;
      expect(item.id, _chaptered);
      expect(item.title, 'Title $_chaptered');
      expect(item.artist, 'Author $_chaptered');
      expect(item.album, 'Chapter 2');
      expect(item.artUri, Uri.file(_cover));
      expect(item.artUri!.scheme, 'file');
      expect(item.duration, _m(10));
      expect(item.extras, {
        'chapterIndex': 1,
        'chapterCount': 3,
        'chapterScoped': true,
      });
    });

    test('the default artwork when the book has no cover', () async {
      rig = _Rig();
      await rig.play(_plain);
      expect(rig.item!.artUri, _default);
      expect(rig.item!.duration, const Duration(hours: 1));
      expect(rig.item!.album, isNotNull); // the file's fallback chapter
    });

    test('the default artwork when the cover file is gone', () async {
      rig = _Rig(existingCovers: {});
      await rig.play(_chaptered);
      expect(rig.item!.artUri, _default);
    });

    test('a chapter change updates the title and length', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(10) - _s(2));
      expect(rig.item!.album, 'Chapter 1');
      await rig.advance(_s(3));
      expect(rig.item!.album, 'Chapter 2');
      expect(rig.state.updatePosition, lessThan(_s(2)));
    });
  });

  group('published PlaybackState', () {
    test('playing', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(5));
      final s = rig.state;
      expect(s.processingState, svc.AudioProcessingState.ready);
      expect(s.playing, isTrue);
      expect(s.updatePosition, _m(5));
      expect(s.bufferedPosition, const Duration(hours: 1));
      expect(s.speed, 1.0);
      expect(s.updateTime, rig.clock.now());
      expect(
        s.systemActions,
        containsAll([svc.MediaAction.seek, svc.MediaAction.playPause]),
      );
    });

    test('paused', () async {
      rig = _Rig();
      await rig.play(_plain);
      await rig.handler.pause();
      await pumpEventQueue();
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
      expect(rig.state.playing, isFalse);
      expect(rig.actions, contains(svc.MediaAction.play));
    });

    test('buffering', () async {
      rig = _Rig();
      await rig.play(_plain);
      rig.backend.simulateBuffering(true);
      await pumpEventQueue();
      expect(rig.state.processingState, svc.AudioProcessingState.buffering);
      expect(rig.state.playing, isTrue);
    });

    test('completed', () async {
      rig = _Rig();
      await rig.play(_plain, at: const Duration(hours: 1) - _s(2));
      await rig.advance(_s(4));
      expect(rig.state.processingState, svc.AudioProcessingState.completed);
      expect(rig.state.playing, isFalse);
    });

    test('error', () async {
      rig = _Rig();
      await rig.play(_broken, at: _m(10) - _s(2));
      await rig.advance(_s(4));
      expect(rig.state.processingState, svc.AudioProcessingState.error);
      expect(rig.state.playing, isFalse);
      expect(rig.state.errorMessage, '2.mp3 is missing');
    });

    test('a speed change is published', () async {
      rig = _Rig();
      await rig.play(_plain);
      await rig.engine.setSpeed(1.75);
      await pumpEventQueue();
      expect(rig.state.speed, 1.75);
    });

    test('ten minutes of playback publish no per-tick states', () async {
      rig = _Rig();
      await rig.play(_plain);
      final count = rig.states.length;
      await rig.advance(_m(10));
      expect(rig.engine.state.position, _m(10));
      expect(rig.states.length, count);
    });
  });

  group('action sets', () {
    test('Android: previous, rewind, play/pause, forward, next', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(12));
      expect(rig.actions, [
        svc.MediaAction.skipToPrevious,
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
        svc.MediaAction.skipToNext,
      ]);
      expect(rig.state.controls, hasLength(lessThanOrEqualTo(5)));
      expect(rig.state.androidCompactActionIndices, [1, 2, 3]);
      expect(
        [for (final c in rig.state.controls) c.label],
        [
          'Previous chapter',
          'Skip back 15 seconds',
          'Pause',
          'Skip forward 30 seconds',
          'Next chapter',
        ],
      );
      expect([
        for (final c in rig.state.controls) c.androidIcon,
      ], everyElement(startsWith('drawable/audio_service_')));
    });

    test('Android: next chapter is left out in the last chapter', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(25));
      expect(rig.actions, [
        svc.MediaAction.skipToPrevious,
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
      ]);
      expect(rig.state.androidCompactActionIndices, [1, 2, 3]);
    });

    test('Android: no chapter actions without chapters', () async {
      rig = _Rig();
      await rig.play(_plain);
      expect(rig.actions, [
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
      ]);
      expect(rig.state.androidCompactActionIndices, [0, 1, 2]);
    });

    test('iOS: rewind, play/pause, forward', () async {
      rig = _Rig(platform: MediaSessionPlatform.ios);
      await rig.play(_chaptered, at: _m(12));
      expect(rig.actions, [
        svc.MediaAction.rewind,
        svc.MediaAction.pause,
        svc.MediaAction.fastForward,
      ]);
      expect(rig.state.androidCompactActionIndices, isNull);
    });

    test('the skip labels follow a changed interval', () async {
      rig = _Rig();
      await rig.load(_plain, at: _m(10));
      await rig.engine.setSkipBackInterval(_s(20));
      await rig.handler.rewind();
      expect(rig.state.controls[0].label, 'Skip back 20 seconds');
    });

    test('Add bookmark is a custom control (PLY-211)', () {
      rig = _Rig();
      final control = toMediaControl(
        const MediaSessionControl(
          MediaSessionCommand.addBookmark,
          'Add bookmark',
        ),
      );
      expect(control?.action, svc.MediaAction.custom);
      expect(control?.customAction?.name, addBookmarkActionName);
      expect(control?.androidIcon, addBookmarkIcon);
    });

    test('the seek has no control of its own', () {
      rig = _Rig();
      expect(
        toMediaControl(
          const MediaSessionControl(MediaSessionCommand.seek, 'Seek'),
        ),
        isNull,
      );
    });
  });

  // PLY-604: Android's system UI keeps a resume card for a dead session only
  // when the media browser's recent root has a playable child; an empty one
  // dropped the card at process death whichever way the book was paused.
  group('media resumption: the recent root', () {
    Future<List<svc.MediaItem>> recent(_Rig rig) =>
        rig.handler.getChildren(svc.AudioService.recentRootId);

    test('a book paused in the app is offered with its progress', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(6));
      await rig.engine.pause();
      await pumpEventQueue();
      final children = await recent(rig);
      expect(children, hasLength(1));
      final item = children.single;
      expect(item.id, _chaptered);
      expect(item.title, 'Title $_chaptered');
      expect(item.artist, 'Author $_chaptered');
      expect(item.artUri, Uri.file(_cover));
      expect(item.playable, isTrue);
      expect(item.duration, _m(30));
      expect(item.extras, {
        completionStatusExtra: completionStatusPartiallyPlayed,
        completionPercentageExtra: closeTo(0.2, 0.001),
      });
    });

    test('a book paused from the notification is offered the same '
        'way', () async {
      rig = _Rig();
      await rig.play(_chaptered, at: _m(6));
      await rig.handler.pause();
      await pumpEventQueue();
      final fromNotification = await recent(rig);
      final inApp = _Rig();
      addTearDown(inApp.dispose);
      await inApp.play(_chaptered, at: _m(6));
      await inApp.engine.pause();
      await pumpEventQueue();
      expect(fromNotification, await recent(inApp));
      expect(fromNotification, hasLength(1));
    });

    test('a loaded book that was never played is offered as not '
        'played', () async {
      rig = _Rig();
      await rig.load(_plain);
      final children = await recent(rig);
      expect(children.single.extras, {
        completionStatusExtra: completionStatusNotPlayed,
        completionPercentageExtra: 0.0,
      });
    });

    test('nothing when no book is loaded', () async {
      rig = _Rig();
      await rig.handler.attach(rig.engine);
      expect(await recent(rig), isEmpty);
    });

    test('nothing after the playing book was deleted', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(3));
      await rig.engine.pause();
      await rig.engine.unload(_plain);
      await pumpEventQueue();
      expect(await recent(rig), isEmpty);
    });

    test('nothing when a file of the book is missing', () async {
      rig = _Rig();
      await rig.play(_broken, at: _m(10) - _s(2));
      await rig.advance(_s(4));
      expect(rig.engine.state.status, PlaybackStatus.error);
      expect(await recent(rig), isEmpty);
    });

    test('nothing when the book is finished', () async {
      rig = _Rig();
      await rig.play(_plain, at: const Duration(hours: 1) - _s(2));
      await rig.advance(_s(4));
      expect(rig.engine.state.status, PlaybackStatus.completed);
      expect(await recent(rig), isEmpty);
    });

    test('a request from a cold start waits for the restore to '
        'attach', () async {
      rig = _Rig();
      await rig.engine.load(_plain);
      await rig.engine.seek(_m(5));
      final pending = recent(rig);
      await pumpEventQueue();
      await rig.handler.attach(rig.engine);
      expect((await pending).single.id, _plain);
    });

    test('nothing after detach', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(3));
      await rig.handler.detach();
      expect(await recent(rig), isEmpty);
    });

    test('the browsable root stays empty', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(3));
      expect(
        await rig.handler.getChildren(svc.AudioService.browsableRootId),
        isEmpty,
      );
    });

    test('the artwork is shared so the system UI can draw it', () async {
      rig = _Rig();
      final shared = <Uri>[];
      rig.handler.shareArtwork = (artwork) async {
        shared.add(artwork);
        return Uri.parse('content://me.nafiulis.golpo.artwork/Covers/c.jpg');
      };
      await rig.play(_chaptered, at: _m(6));
      await rig.engine.pause();
      final item = (await recent(rig)).single;
      expect(shared, [Uri.file(_cover)]);
      expect(
        item.artUri,
        Uri.parse('content://me.nafiulis.golpo.artwork/Covers/c.jpg'),
      );
    });

    test('an artwork that cannot be shared is left out', () async {
      rig = _Rig();
      rig.handler.shareArtwork = (_) async => null;
      await rig.play(_chaptered, at: _m(6));
      await rig.engine.pause();
      expect((await recent(rig)).single.artUri, Uri.file(_cover));
    });
  });

  // PLY-604: Android keeps the resume card after its book is gone and gives
  // the app no way to remove it; a press on it that wakes the app and finds
  // nothing to play is reported so the app can say so.
  group('a play press that woke the app', () {
    test('finding nothing to play reports the failure', () async {
      rig = _Rig();
      var failures = 0;
      rig.handler.onWakePlayFailed = () async => failures++;
      await rig.handler.play();
      await rig.handler.attach(rig.engine);
      rig.handler.openLastPlayed = () async {};
      await rig.handler.deliverPending();
      expect(rig.engine.state.status, PlaybackStatus.idle);
      expect(failures, 1);
    });

    test('a book in error reports the failure', () async {
      rig = _Rig();
      var failures = 0;
      rig.handler.onWakePlayFailed = () async => failures++;
      await rig.handler.play();
      await rig.handler.attach(rig.engine);
      await rig.engine.load('gone');
      await rig.handler.deliverPending();
      expect(rig.engine.state.status, PlaybackStatus.error);
      expect(failures, 1);
    });

    test('that plays reports nothing', () async {
      rig = _Rig();
      var failures = 0;
      rig.handler.onWakePlayFailed = () async => failures++;
      await rig.handler.play();
      await rig.handler.attach(rig.engine);
      await rig.engine.load(_plain);
      await rig.handler.deliverPending();
      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(failures, 0);
    });

    test('a later play with nothing loaded reports nothing', () async {
      rig = _Rig();
      var failures = 0;
      rig.handler.onWakePlayFailed = () async => failures++;
      await rig.handler.attach(rig.engine);
      await rig.handler.deliverPending();
      await rig.handler.play();
      expect(failures, 0);
    });
  });

  group('service lifecycle', () {
    test('playing keeps the service in the foreground; paused leaves the '
        'notification', () async {
      rig = _Rig();
      await rig.play(_plain);
      expect(rig.state.playing, isTrue);
      await rig.handler.pause();
      await pumpEventQueue();
      expect(rig.state.playing, isFalse);
      expect(rig.state.processingState, isNot(svc.AudioProcessingState.idle));
    });

    test('stop saves and ends the session; playing again restores '
        'it', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(3));
      await rig.advance(_s(9));
      await rig.handler.stop();
      // Paused and saved at once; the session ends a moment later (after
      // the system UI removed a hidden card, PLY-604).
      expect(rig.engine.state.status, PlaybackStatus.paused);
      expect(
        rig.store.durablePositions[_plain],
        (_m(3) + _s(9)).inMilliseconds,
      );
      expect(rig.state.processingState, isNot(svc.AudioProcessingState.idle));
      await rig.advance(rig.handler.stopSessionDelay);
      expect(rig.state.processingState, svc.AudioProcessingState.idle);
      await rig.engine.play();
      await pumpEventQueue();
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
      expect(rig.state.playing, isTrue);
    });

    test('playing again before the session ends keeps it', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(3));
      await rig.handler.stop();
      await rig.engine.play();
      await rig.advance(rig.handler.stopSessionDelay + _s(1));
      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
    });

    test('dismissing the paused notification stops', () async {
      rig = _Rig();
      await rig.play(_plain);
      await rig.handler.pause();
      await rig.handler.onNotificationDeleted();
      await rig.advance(rig.handler.stopSessionDelay);
      expect(rig.state.processingState, svc.AudioProcessingState.idle);
    });

    test('task removed while playing: playback and notification '
        'stay', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(2));
      await rig.handler.onTaskRemoved();
      await rig.advance(_s(30));
      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(rig.state.playing, isTrue);
      expect(rig.state.processingState, svc.AudioProcessingState.ready);
      // Saved at the removal and every 5 s of audio since.
      expect(
        rig.store.durablePositions[_plain],
        (_m(2) + _s(30)).inMilliseconds,
      );
    });

    test('task removed while paused: saved and stopped', () async {
      rig = _Rig();
      await rig.play(_plain, at: _m(2));
      await rig.advance(_s(6));
      await rig.handler.pause();
      await rig.handler.onTaskRemoved();
      expect(rig.state.processingState, svc.AudioProcessingState.idle);
      expect(
        rig.store.durablePositions[_plain],
        (_m(2) + _s(6)).inMilliseconds,
      );
    });

    test('detach publishes idle and stops forwarding', () async {
      rig = _Rig();
      await rig.play(_plain);
      await rig.handler.detach();
      expect(rig.state.processingState, svc.AudioProcessingState.idle);
      await rig.handler.pause();
      expect(rig.engine.state.status, PlaybackStatus.playing);
    });
  });

  group('configuration', () {
    test('notification channel and foreground settings', () {
      rig = _Rig();
      final config = playbackServiceConfig(
        skipBack: _s(20),
        skipForward: _s(45),
      );
      expect(config.androidNotificationChannelName, 'Playback');
      expect(config.androidNotificationChannelId, playbackChannelId);
      expect(config.androidNotificationChannelDescription, isNotEmpty);
      expect(config.androidNotificationIcon, 'drawable/ic_stat_golpo');
      expect(config.androidStopForegroundOnPause, isTrue);
      expect(config.androidNotificationOngoing, isFalse);
      expect(config.androidShowNotificationBadge, isFalse);
      expect(config.androidNotificationClickStartsActivity, isTrue);
      expect(config.artDownscaleWidth, defaultArtworkSize);
      expect(config.artDownscaleHeight, defaultArtworkSize);
      expect(config.rewindInterval, _s(20));
      expect(config.fastForwardInterval, _s(45));
    });

    test('no media session on the host', () async {
      rig = _Rig();
      expect(mediaSessionSupported, isFalse);
      expect(await connectAudioService(rig.engine), isNull);
    });

    test('playBook connects the session after load, before play', () async {
      rig = _Rig();
      final seen = <PlaybackStatus>[];
      final container = ProviderContainer(
        overrides: [
          playbackEngineProvider.overrideWith((ref) async => rig.engine),
          bookSourceProvider.overrideWith((ref) async => rig.source),
          mediaSessionConnectorProvider.overrideWithValue((engine) async {
            seen.add(engine.state.status);
            await rig.handler.attach(engine);
            return rig.handler;
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(playBookProvider)(_plain);
      await container.read(playBookProvider)(_chaptered);
      await pumpEventQueue();
      expect(seen, [PlaybackStatus.ready], reason: 'connected once');
      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(rig.state.playing, isTrue);
      expect(rig.item!.id, _chaptered);
    });

    test('the session starts the last played book for a play button', () async {
      rig = _Rig();
      final container = ProviderContainer(
        overrides: [
          playbackEngineProvider.overrideWith((ref) async => rig.engine),
          bookSourceProvider.overrideWith((ref) async => rig.source),
          playbackStoreProvider.overrideWith((ref) async => rig.store),
          mediaSessionConnectorProvider.overrideWithValue((engine) async {
            await rig.handler.attach(engine);
            return rig.handler;
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(playBookProvider)(_plain);
      await rig.engine.pause();
      expect(rig.handler.openLastPlayed, isNotNull);
      await rig.handler.openLastPlayed!();
      await pumpEventQueue();
      expect(rig.engine.state.status, PlaybackStatus.playing);
      expect(rig.item!.id, _plain);
    });

    for (final (name, press) in <(String, Future<void> Function(_Rig))>[
      ('pause', (rig) => rig.handler.pause()),
      ('stop', (rig) => rig.handler.stop()),
      (
        'one press of a headset',
        (rig) async {
          unawaited(rig.handler.click());
          await rig.advance(_window);
        },
      ),
    ]) {
      test('$name while a summary is read aloud means silence', () async {
        rig = _Rig();
        final voice = FakeSystemVoice();
        final container = ProviderContainer(
          overrides: [
            playbackEngineProvider.overrideWith((ref) async => rig.engine),
            bookSourceProvider.overrideWith((ref) async => rig.source),
            mediaSessionConnectorProvider.overrideWithValue((engine) async {
              await rig.handler.attach(engine);
              return rig.handler;
            }),
            systemVoiceProvider.overrideWithValue(voice),
            recapLanguageProvider.overrideWithValue((_) async => 'en'),
            recapTextIdProvider.overrideWith((ref, _) => Stream.value('text')),
            recapProvider.overrideWith(
              (ref, _) => Completer<RecapView>().future,
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(playBookProvider)(_plain);
        const key = (_plain, SummarySubject.storySoFar());
        unawaited(
          container.read(recapReadingProvider.notifier).read(key, 'Text.'),
        );
        await pumpEventQueue();
        expect(voice.isSpeaking, isTrue);
        await press(rig);
        await pumpEventQueue();
        expect(voice.isSpeaking, isFalse);
        expect(container.read(recapReadingProvider), isNull);
        expect(rig.engine.state.status, PlaybackStatus.paused);
      });
    }

    // Drawing the artwork needs the engine's rasteriser (Picture.toImage),
    // which does not complete in the host test environment; the device run
    // covers it. Here: an existing file is reused, never redrawn.
    test('the default artwork file is reused once written', () async {
      rig = _Rig();
      final dir = Directory.systemTemp.createTempSync('golpo_artwork');
      addTearDown(() => dir.deleteSync(recursive: true));
      final existing = File('${dir.path}/media/$defaultArtworkFileName')
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final file = await ensureDefaultArtwork(dir);
      expect(file.path, existing.path);
      expect(file.readAsBytesSync(), [1, 2, 3]);
      expect(file.uri.scheme, 'file');
    });
  });
}
