@Timeout(Duration(seconds: 30))
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../../steps/playback_world.dart';
import '../../support/cast_session_world.dart';

Duration _m(int m, [int s = 0]) => Duration(minutes: m, seconds: s);
Duration _s(int s) => Duration(seconds: s);

void main() {
  late CastWorld w;
  setUp(() => w = CastWorld.standalone());

  void near(Duration actual, Duration expected, [int seconds = 1]) => expect(
    (actual - expected).abs(),
    lessThanOrEqualTo(_s(seconds)),
    reason: '$actual, expected about $expected',
  );

  group('start', () {
    test(
      'while playing: the receiver plays on, no pause is recorded',
      () async {
        await w.engine.setSpeed(1.5);
        await w.playOnPhone(_m(20));
        await w.engine.setSpeed(1.5);
        await w.openPicker();
        await w.coordinator.select('remote:kitchen');
        await w.settle();
        w.expectOnKitchen(playing: true);
        near(w.speakerPosition, _m(20));
        expect(w.receiver.rate, 1.5);
        expect(
          w.states.map((s) => s.status),
          isNot(contains(PlaybackStatus.paused)),
        );
        await w.advance(_s(10));
        near(w.state.position, _m(20, 15));
        near(w.state.position, w.speakerPosition);
      },
    );

    test('while paused: the receiver is ready and silent', () async {
      await w.playOnPhone(_m(20));
      await w.playback.pause();
      await w.openPicker();
      await w.coordinator.select('remote:kitchen');
      await w.settle();
      w.expectOnKitchen(playing: false);
      expect(w.speakerPosition, _m(20));
      expect(w.client.calls, isNot(contains('play')));
      await w.playback.play();
      w.expectOnKitchen(playing: true);
    });

    test('the phone plays until the receiver has the file', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      final loading = Completer<void>();
      w.client.gate = (call) async {
        if (call == 'load') await loading.future;
      };
      final moving = w.coordinator.select('remote:kitchen');
      await pumpEventQueue();
      w.playback.clock.advance(_s(5));
      await pumpEventQueue();
      expect(w.phone.status.isSounding, isTrue);
      expect(w.coordinator.current?.id, 'local:speaker');
      loading.complete();
      await moving;
      await w.settle();
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(20, 5));
    });

    test('a pause pressed while the receiver loads stays a pause', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.gate = (call) async {
        if (call == 'load') await w.engine.pause();
      };
      await w.coordinator.select('remote:kitchen');
      await w.settle();
      w.expectOnKitchen(playing: false);
    });

    for (final call in ['connect', 'load']) {
      test('a receiver that refuses $call leaves the phone playing', () async {
        await w.playOnPhone(_m(20));
        await w.openPicker();
        w.client.refuse.add(call);
        expect(
          await w.coordinator.select('remote:kitchen'),
          OutputSwitchOutcome.failed,
        );
        expect(w.phone.status.isSounding, isTrue);
        expect(w.state.position, _m(20));
        expect(w.states, isEmpty);
        expect(w.client.connected, isNull);
        expect(w.session.state.phase, RemoteSessionPhase.idle);
      });
    }

    test('a receiver that refuses play gives the book back', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.refuse.add('play');
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      await w.settle();
      expect(w.phone.status.isSounding, isTrue);
      expect(w.state.status, PlaybackStatus.playing);
      near(w.state.position, _m(20));
      expect(w.receiver.isPlaying, isFalse);
      expect(w.overlapped, isFalse);
    });

    test('a connect without an answer fails after 15 seconds', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      final answer = Completer<void>();
      w.client.gate = (call) async {
        if (call == 'connect') await answer.future;
      };
      final outcome = w.session.start('kitchen');
      await pumpEventQueue();
      expect(w.session.state.phase, RemoteSessionPhase.connecting);
      w.playback.clock.advance(CastSessionLimits.connectTimeout);
      expect(await outcome, RemoteStartOutcome.failed);
      expect(w.phone.status.isSounding, isTrue);
      // The session that comes too late is ended.
      answer.complete();
      await w.settle();
      expect(w.client.connected, isNull);
      expect(w.phone.status.isSounding, isTrue);
    });

    test('choosing this phone while it connects cancels it', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      final answer = Completer<void>();
      w.client.gate = (call) async {
        if (call == 'connect') await answer.future;
      };
      final started = w.session.start('kitchen');
      await pumpEventQueue();
      expect(
        await w.coordinator.select('local:speaker'),
        OutputSwitchOutcome.moved,
      );
      expect(await started, RemoteStartOutcome.superseded);
      answer.complete();
      await w.settle();
      expect(w.client.connected, isNull);
      expect(w.phone.status.isSounding, isTrue);
      expect(w.port.switches, isEmpty);
    });

    test('a speaker that is gone is unavailable', () async {
      await w.playOnPhone();
      expect(await w.session.start('attic'), RemoteStartOutcome.unavailable);
      expect(w.phone.status.isSounding, isTrue);
    });

    test('without a book the next book opens on the receiver', () async {
      await w.openPicker();
      await w.coordinator.select('remote:kitchen');
      await w.playback.play();
      w.expectOnKitchen(playing: true);
    });
  });

  group('end', () {
    test('while playing: the receiver stops, the phone is paused', () async {
      await w.playOnKitchen(_m(45));
      await w.engine.setSpeed(1.5);
      await w.advance(_s(10));
      final at = w.speakerPosition;
      await w.coordinator.select('local:speaker');
      await w.settle();
      expect(w.receiver.url, isNull);
      expect(w.client.calls.last, 'disconnect');
      expect(w.addresses.closed, 1);
      await w.expectPausedOnPhone(at);
      expect(w.phone.speed, 1.5);
      expect(w.session.state.lastEnd?.message, isNull);
      await w.playback.play();
      expect(w.phone.status.isSounding, isTrue);
    });

    test('while paused', () async {
      await w.playOnKitchen(_m(45));
      await w.playback.pause();
      await w.coordinator.select('local:speaker');
      await w.settle();
      await w.expectPausedOnPhone(_m(45), within: Duration.zero);
    });

    test('a receiver that does not confirm still leaves the phone '
        'paused, and is stopped when it comes back', () async {
      await w.playOnKitchen(_m(45));
      w.client.refuse.add('disconnect');
      await w.session.end();
      await w.settle();
      w.client.refuse.clear();
      await w.expectPausedOnPhone(_m(45));
      w.client
        ..dropConnection()
        ..restoreConnection();
      await w.settle();
      expect(w.client.connected, isNull);
    });

    test('another speaker takes the book over, paused', () async {
      await w.playOnKitchen(_m(45));
      await w.coordinator.select('remote:den');
      await w.settle();
      expect(w.coordinator.current?.id, 'remote:den');
      expect(w.state.status, PlaybackStatus.paused);
      near(w.speakerPosition, _m(45));
      expect(w.overlapped, isFalse);
    });

    test('boost, ducking and fade never reach the speaker', () async {
      await w.engine.setVolumeBoost(on: true);
      await w.playOnKitchen();
      await w.engine.setFadeGain(0.1);
      await w.engine.setDucked(ducked: true);
      expect(w.client.calls.where((c) => c.startsWith('volume')), isEmpty);
      await w.engine.setFadeGain(1);
      await w.engine.setDucked(ducked: false);
      await w.session.end();
      expect(w.phone.volume, PlaybackEngine.volumeBoostGain);
    });

    test('a receiver that ends the session explains itself', () async {
      await w.playOnKitchen(_m(10));
      await w.advance(_s(3));
      w.client.endSession();
      await w.settle();
      expect(
        w.session.state.lastEnd?.message,
        'Kitchen stopped playing. The book is paused on this phone.',
      );
      await w.expectPausedOnPhone(_m(10, 3));
    });

    test('an app that plays its own audio there is left alone', () async {
      await w.playOnKitchen(_m(10));
      w.receiver.load(Uri.parse('http://other.test/song.mp3'), Duration.zero);
      w.receiver.play();
      await w.settle();
      expect(w.client.calls.last, 'leave');
      expect(w.receiver.isPlaying, isTrue);
      expect(w.phone.status.playing, isFalse);
      near(w.state.position, _m(10));
    });
  });

  // What keeps the phone's CPU awake while the speaker plays (task 7.27).
  test('the media service is told "playing" without a break, over the end of '
      'a file and a drop, until the pause', () async {
    final w = CastWorld.standalone(files: [_m(1), _m(30)]);
    await w.playOnKitchen(_s(50));
    w.states.clear();
    await w.advance(_s(20));
    expect(w.receiver.url!.pathSegments.first, '1', reason: 'second file');
    w.client.dropConnection();
    await w.advance(_s(10));
    w.client.restoreConnection();
    await w.advance(_s(10));
    w.expectOnKitchen(playing: true);
    bool playing(PlaybackState s) => mediaSessionProcessing(s.status).$2;
    expect(w.states, isNotEmpty);
    expect(w.states.where((s) => !playing(s)), isEmpty);
    await w.playback.pause();
    await w.settle();
    expect(playing(w.state), isFalse);
  });

  group('drop', () {
    test('and return: the position follows the speaker', () async {
      await w.playOnKitchen(_m(10));
      w.client.dropConnection();
      await w.advance(_s(10));
      expect(w.session.state.statusText, 'Reconnecting');
      expect(w.coordinator.current?.id, 'remote:kitchen');
      near(w.state.position, _m(10));
      w.client.restoreConnection();
      await w.settle();
      w.expectOnKitchen(playing: true);
      expect(w.session.state.statusText, isNull);
      near(w.state.position, _m(10, 10));
      await w.advance(_m(1));
      w.expectOnKitchen(playing: true);
    });

    test('the receiver gave up meanwhile: it plays again from there', () async {
      await w.playOnKitchen(_m(10));
      w.client.dropConnection();
      await w.advance(_s(5));
      w.receiver.fail();
      w.client.restoreConnection();
      await w.settle();
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(10));
    });

    test('a pause and a seek pressed meanwhile are done on return', () async {
      await w.playOnKitchen(_m(10));
      w.client.dropConnection();
      await w.advance(_s(2));
      await w.playback.pause();
      expect(w.state.status, PlaybackStatus.paused);
      await w.playback.seek(_m(30));
      await w.engine.setSpeed(1.25);
      expect(w.state.position, _m(30));
      w.client.restoreConnection();
      await w.settle();
      w.expectOnKitchen(playing: false);
      expect(w.speakerPosition, _m(30));
      expect(w.state.position, _m(30));
      expect(w.receiver.rate, 1.25);
    });

    test('without return: paused on the phone at the last position, and a '
        'speaker that comes back later is stopped', () async {
      await w.playOnKitchen(_m(10));
      await w.advance(_s(7));
      w.client.dropConnection();
      await w.advance(_s(29));
      expect(w.session.state.phase, RemoteSessionPhase.reconnecting);
      await w.advance(_s(1));
      expect(
        w.session.state.lastEnd?.message,
        'Golpo lost the connection to Kitchen. '
        'The book is paused on this phone.',
      );
      await w.expectPausedOnPhone(_m(10, 7));
      w.client.connected = kitchen;
      w.client.restoreConnection();
      await w.settle();
      expect(w.receiver.isPlaying, isFalse);
      expect(w.client.connected, isNull);
      expect(w.state.status, PlaybackStatus.paused);
    });

    test('while a command waits for its answer', () async {
      await w.playOnKitchen(_m(10));
      w.client.gate = (call) async {
        if (call == 'seek') {
          w.client.dropConnection();
          await Completer<void>().future;
        }
      };
      await w.playback.seek(_m(20));
      expect(w.state.position, _m(20));
      w.client.gate = null;
      w.client.restoreConnection();
      await w.settle();
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(20));
    });
  });

  group('a book of several files', () {
    setUp(() => w = CastWorld.standalone(files: [_m(10), _m(10), _m(10)]));

    test('moves in the middle of a file, crosses files, comes back', () async {
      await w.playOnKitchen(_m(19, 50));
      expect(w.speakerPosition, _m(19, 50));
      await w.advance(_s(15));
      w.expectOnKitchen(playing: true);
      expect(w.state.fileIndex, 2);
      near(w.state.position, _m(20, 5), 2);
      await w.playback.seek(_m(5));
      expect(w.speakerPosition, _m(5));
      w.expectOnKitchen(playing: true);
      await w.session.end();
      await w.settle();
      expect(w.phone.currentIndex, 0);
      await w.expectPausedOnPhone(_m(5));
    });

    test('a file that ends while the network is gone', () async {
      await w.playOnKitchen(_m(9, 55));
      w.client.dropConnection();
      await w.advance(_s(10));
      w.client.restoreConnection();
      await w.advance(_s(3));
      w.expectOnKitchen(playing: true);
      expect(w.state.fileIndex, 1);
      near(w.state.position, _m(10, 3));
    });

    test('the end of the book on the speaker finishes it', () async {
      await w.playOnKitchen(_m(29, 55));
      await w.advance(_s(8));
      expect(w.state.status, PlaybackStatus.completed);
      expect(w.state.position, _m(30));
      expect(
        (await w.playback.store.load(PlaybackWorld.bookId))!.finished,
        isTrue,
      );
    });

    test('a length the receiver guesses wrong does not move the '
        'book positions', () async {
      await w.playOnPhone(_m(12));
      final total = w.state.total;
      w.receiver.durations.updateAll((_, d) => d + _s(20));
      await w.openPicker();
      await w.coordinator.select('remote:kitchen');
      await w.settle();
      expect(w.state.total, total);
      near(w.state.position, _m(12));
    });
  });

  group('speaker', () {
    test('a seek back made on the speaker is shown and saved', () async {
      await w.playOnKitchen(_m(30));
      await w.playback.pause();
      w.receiver.seek(_m(12));
      await w.settle();
      expect(w.state.position, _m(12));
      final saved = await w.playback.store.load(PlaybackWorld.bookId);
      expect(saved!.positionMs, _m(12).inMilliseconds);
    });

    test('quick volume presses add up and stop at the ends', () async {
      await w.playOnKitchen();
      expect(w.session.state.volume, 0.5);
      for (var i = 0; i < 3; i++) {
        expect(w.session.handleVolumeButton(up: true), isTrue);
      }
      await w.settle();
      expect(w.receiver.volume, closeTo(0.65, 0.001));
      expect(w.session.state.volume, closeTo(0.65, 0.001));
      await w.session.setVolume(3);
      expect(w.receiver.volume, 1);
      await w.session.end();
      expect(w.session.handleVolumeButton(up: true), isFalse);
    });

    test('a receiver that ignores speed', () async {
      w = CastWorld.standalone(maxRate: 1);
      await w.playOnKitchen(_m(10));
      await w.engine.setSpeed(2);
      await w.settle();
      expect(w.session.state.shownSpeed(2), 1);
      expect(w.session.state.speedNote(2), 'Limited by this device');
      await w.advance(_s(20));
      near(w.state.position, _m(10, 20));
      near(w.state.position, w.speakerPosition);
    });
  });

  test('a session the transport brings along at launch is not used', () async {
    w.client.connected = kitchen;
    w.client.restoreConnection();
    await w.playOnPhone(_m(3));
    await w.openPicker();
    expect(w.session.state.phase, RemoteSessionPhase.idle);
    expect(w.coordinator.current?.id, 'local:speaker');
    expect(w.client.calls, isEmpty);
  });

  test('the receiver in use keeps its row when discovery stops', () async {
    await w.playOnKitchen();
    w.client.emptyList();
    await w.settle();
    expect(w.coordinator.current?.id, 'remote:kitchen');
  });

  test('another book opened while casting plays on the speaker', () async {
    w.playback.defineBook([_m(60)], ids: [PlaybackWorld.bookId, 'other']);
    await w.playOnKitchen(_m(10));
    await w.engine.load('other');
    expect(w.receiver.isPlaying, isFalse);
    await w.engine.play();
    expect(w.receiver.url?.path, endsWith('/books/other/1.mp3'));
    expect(w.receiver.position, Duration.zero);
    w.expectOnKitchen(playing: true);
  });

  test('iOS ignores the session', () async {
    await w.playOnPhone();
    final c = DefaultOutputCoordinator(
      platform: OutputPlatform.ios,
      local: w.port,
      session: w.session,
    );
    await c.start();
    expect(c.session, isNull);
    expect(c.remote, isNull);
    expect(c.choices.map((r) => r.id), ['local:speaker']);
    await c.dispose();
  });
}
