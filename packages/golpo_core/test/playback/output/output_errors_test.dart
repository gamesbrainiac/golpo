@Tags(['audio-output'])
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

  void near(Duration actual, Duration expected) => expect(
    (actual - expected).abs(),
    lessThanOrEqualTo(_s(1)),
    reason: '$actual, expected about $expected',
  );

  /// The phone is the output, the saved position is the engine's, and the
  /// receiver is silent.
  Future<void> expectSavedAndSilent() async {
    final saved = await w.playback.store.load(PlaybackWorld.bookId);
    expect(saved, isNotNull);
    near(Duration(milliseconds: saved!.positionMs), w.state.position);
    expect(w.receiver.isPlaying, isFalse);
    expect(w.overlapped, isFalse);
    expect(w.coordinator.current?.id, 'local:speaker');
  }

  /// A failed start changes nothing: the phone sounds iff it did.
  group('a choice that does not start', () {
    test(
      'while playing: the phone plays on and the position is kept',
      () async {
        await w.playOnPhone(_m(20));
        await w.openPicker();
        w.client.refuse.add('connect');
        expect(
          await w.coordinator.select('remote:kitchen'),
          OutputSwitchOutcome.failed,
        );
        await w.settle();
        expect(
          w.session.state.failure?.kind,
          RemoteStartFailureKind.connectionFailed,
        );
        expect(w.phone.status.isSounding, isTrue);
        expect(w.state.status, PlaybackStatus.playing);
        await w.advance(_s(10));
        near(w.state.position, _m(20, 10));
        await expectSavedAndSilent();
      },
    );

    test('while paused: nothing sounds, now or later', () async {
      await w.playOnPhone(_m(20));
      await w.engine.pause();
      await w.openPicker();
      final at = w.state.position;
      for (final fail in [
        () => w.client.refuse.add('connect'),
        () => w.client.refuse
          ..clear()
          ..add('load'),
      ]) {
        fail();
        expect(
          await w.coordinator.select('remote:kitchen'),
          OutputSwitchOutcome.failed,
        );
        await w.advance(_m(1));
        expect(w.state.status, PlaybackStatus.paused);
        expect(w.state.position, at);
        expect(w.phone.status.playing, isFalse, reason: 'no surprise sound');
        await expectSavedAndSilent();
      }
    });

    test(
      'a failure of every kind leaves "This phone" as the way back',
      () async {
        await w.playOnPhone(_m(20));
        await w.openPicker();
        w.client.refuse.add('connect');
        await w.coordinator.select('remote:kitchen');
        expect(
          w.coordinator.choices.where((c) => c.id == 'local:speaker'),
          isNotEmpty,
        );
        expect(w.coordinator.current?.id, 'local:speaker');
        // Choosing it again changes nothing and keeps the failure's cause gone.
        expect(
          await w.coordinator.select('local:speaker'),
          OutputSwitchOutcome.moved,
        );
        expect(w.session.state.failure, isNull);
        expect(w.phone.status.isSounding, isTrue);
      },
    );
  });

  group('device unavailable', () {
    test('names the speaker, offers Retry and stays where it was', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      // The row is still there when the speaker is tapped.
      w.client.removeDevice('kitchen');
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      final failure = w.session.state.failure!;
      expect(failure.kind, RemoteStartFailureKind.unavailable);
      expect(failure.message, 'Kitchen is not available');
      expect(failure.canRetry, isTrue);
      expect(failure.canTakeOver, isFalse);
      expect(w.client.calls.where((c) => c.startsWith('connect')), isEmpty);
      expect(w.phone.status.isSounding, isTrue);
      await expectSavedAndSilent();
    });

    test('Retry works once the speaker is back', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.removeDevice('kitchen');
      await w.coordinator.select('remote:kitchen');
      expect(await w.session.retry(), RemoteStartOutcome.unavailable);
      w.client.addDevice(kitchen);
      expect(await w.session.retry(), RemoteStartOutcome.started);
      await w.settle();
      expect(w.session.state.failure, isNull);
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(20));
    });

    test('a receiver that never was known gets a plain name', () async {
      await w.playOnPhone();
      expect(await w.session.start('attic'), RemoteStartOutcome.unavailable);
      expect(w.session.state.failure?.message, 'That speaker is not available');
    });

    test('a running session on another speaker is not touched', () async {
      await w.playOnKitchen(_m(20));
      expect(await w.session.start('attic'), RemoteStartOutcome.unavailable);
      w.expectOnKitchen(playing: true);
      expect(w.session.state.failure?.message, 'That speaker is not available');
      // Ending the session clears the notice.
      await w.session.end();
      expect(w.session.state.failure, isNull);
    });
  });

  group('connection failed', () {
    test(
      'after 15 seconds: Retry is offered, the phone went on playing',
      () async {
        await w.playOnPhone(_m(20));
        await w.openPicker();
        final answer = Completer<void>();
        w.client.gate = (call) async {
          if (call == 'connect') await answer.future;
        };
        final outcome = w.coordinator.select('remote:kitchen');
        await pumpEventQueue();
        w.playback.clock.advance(CastSessionLimits.connectTimeout);
        expect(await outcome, OutputSwitchOutcome.failed);
        final failure = w.session.state.failure!;
        expect(failure.kind, RemoteStartFailureKind.connectionFailed);
        expect(failure.canRetry, isTrue);
        expect(failure.message, contains('Kitchen'));
        near(w.state.position, _m(20, 15));
        expect(w.phone.status.isSounding, isTrue);
        answer.complete();
        await w.settle();
        await expectSavedAndSilent();
      },
    );

    test('Retry takes the same speaker again and moves the book', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.refuse.add('connect');
      await w.coordinator.select('remote:kitchen');
      expect(w.session.state.failure, isNotNull);
      await w.advance(_s(30));
      w.client.refuse.clear();
      expect(await w.session.retry(), RemoteStartOutcome.started);
      await w.settle();
      expect(w.session.state.failure, isNull);
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(20, 30));
    });

    test('a speaker that refuses the book also counts as failed', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.refuse.add('load');
      await w.coordinator.select('remote:kitchen');
      expect(
        w.session.state.failure?.kind,
        RemoteStartFailureKind.connectionFailed,
      );
      expect(w.phone.status.isSounding, isTrue);
      await expectSavedAndSilent();
    });

    test('Cancel clears the error and the book plays on', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.refuse.add('connect');
      await w.coordinator.select('remote:kitchen');
      w.session.dismissFailure();
      expect(w.session.state.failure, isNull);
      expect(await w.session.retry(), RemoteStartOutcome.superseded);
      expect(w.phone.status.isSounding, isTrue);
    });

    test('a new choice clears the earlier error', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.refuse.add('connect');
      await w.coordinator.select('remote:kitchen');
      w.client.refuse.clear();
      expect(
        await w.coordinator.select('remote:den'),
        OutputSwitchOutcome.moved,
      );
      expect(w.session.state.failure, isNull);
      expect(w.session.state.device, den);
    });
  });

  group('receiver busy', () {
    test('is not taken: a message with Take over and Cancel', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.busy.add('kitchen');
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      final failure = w.session.state.failure!;
      expect(failure.kind, RemoteStartFailureKind.busy);
      expect(
        failure.message,
        'Kitchen is in use by another app. '
        'You can take it over or cancel.',
      );
      expect(failure.canTakeOver, isTrue);
      expect(failure.canRetry, isFalse);
      expect(w.client.calls, ['connect:kitchen', 'disconnect']);
      expect(w.client.busy, contains('kitchen'));
      expect(w.phone.status.isSounding, isTrue);
      await expectSavedAndSilent();
    });

    test('Take over moves the book there, at the same position', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.busy.add('kitchen');
      await w.coordinator.select('remote:kitchen');
      await w.advance(_s(20));
      expect(await w.session.takeOver(), RemoteStartOutcome.started);
      await w.settle();
      expect(w.client.calls, contains('connect:kitchen:takeover'));
      expect(w.session.state.failure, isNull);
      w.expectOnKitchen(playing: true);
      near(w.speakerPosition, _m(20, 20));
    });

    test('Take over that fails leaves the phone playing', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.client.busy.add('kitchen');
      await w.coordinator.select('remote:kitchen');
      w.client.refuse.add('connect');
      expect(await w.session.takeOver(), RemoteStartOutcome.failed);
      expect(
        w.session.state.failure?.kind,
        RemoteStartFailureKind.connectionFailed,
      );
      expect(w.phone.status.isSounding, isTrue);
      await expectSavedAndSilent();
    });

    test('Cancel and Take over without a busy receiver do nothing', () async {
      await w.playOnPhone(_m(20));
      expect(await w.session.takeOver(), RemoteStartOutcome.superseded);
      w.session.dismissFailure();
      expect(w.client.calls, isEmpty);
    });
  });

  group('a format the receiver cannot play', () {
    test('is refused before anything is asked of the receiver', () async {
      final wma = CastWorld.standalone(extension: 'wma');
      await wma.playOnPhone(_m(20));
      await wma.openPicker();
      expect(
        await wma.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      final failure = wma.session.state.failure!;
      expect(failure.kind, RemoteStartFailureKind.unsupportedFormat);
      expect(failure.message, contains('WMA'));
      expect(failure.canRetry, isFalse);
      expect(wma.client.calls, isEmpty);
      expect(wma.addresses.closed, 0);
      expect(wma.phone.status.isSounding, isTrue);
      expect(wma.overlapped, isFalse);
    });

    test('a file without an extension says so without a name', () {
      expect(
        const RemoteStartFailure(
          RemoteStartFailureKind.unsupportedFormat,
          kitchen,
          format: 'unknown',
        ).message,
        'Kitchen cannot play this kind of file. The book stays on this phone.',
      );
    });
  });

  group('no network', () {
    test('the phone is not on a network the speaker can reach', () async {
      await w.playOnPhone(_m(20));
      await w.openPicker();
      w.addresses.leaveNetwork();
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      final failure = w.session.state.failure!;
      expect(failure.kind, RemoteStartFailureKind.notOnNetwork);
      expect(failure.canRetry, isTrue);
      expect(w.client.calls, isEmpty);
      expect(w.phone.status.isSounding, isTrue);
      w.addresses.rejoinNetwork();
      expect(await w.session.retry(), RemoteStartOutcome.started);
      await w.settle();
      w.expectOnKitchen(playing: true);
    });
  });

  /// Whatever happens to a running session, the book ends up paused on the
  /// phone at the last position, nothing sounds from the phone by itself, and
  /// the listener can play on the phone.
  group('a session that is lost', () {
    test(
      'after 30 seconds out of reach: paused on the phone, play works',
      () async {
        await w.playOnKitchen(_m(20));
        w.client.dropConnection();
        await w.advance(CastSessionLimits.reconnectTimeout);
        await w.expectPausedOnPhone(_m(20), within: _s(2));
        expect(
          w.session.state.lastEnd?.reason,
          RemoteSessionEndReason.unreachable,
        );
        expect(w.session.state.lastEnd?.message, isNotNull);
        // The way back: play sounds on the phone, and only then.
        await w.playback.play();
        expect(w.phone.status.isSounding, isTrue);
        expect(w.state.status, PlaybackStatus.playing);
        // A speaker that could not be reached when the session ended keeps
        // playing until it is back, when it is stopped (last test here):
        // nothing from this side can silence it. What matters here is that
        // the phone stayed silent until the listener pressed play.
      },
    );

    test('the receiver stops elsewhere: paused on the phone', () async {
      await w.playOnKitchen(_m(20));
      w.client.endSession();
      await w.settle();
      await w.expectPausedOnPhone(_m(20), within: _s(2));
    });

    test('This phone while reconnecting is the way back', () async {
      await w.playOnKitchen(_m(20));
      w.client.dropConnection();
      await w.advance(_s(10));
      expect(w.session.state.statusText, 'Reconnecting');
      expect(
        await w.coordinator.select('local:speaker'),
        OutputSwitchOutcome.moved,
      );
      await w.settle();
      await w.expectPausedOnPhone(_m(20), within: _s(2));
    });

    test('a receiver that comes back late is stopped, not heard', () async {
      await w.playOnKitchen(_m(20));
      w.client.dropConnection();
      await w.advance(CastSessionLimits.reconnectTimeout);
      await w.expectPausedOnPhone(_m(20), within: _s(2));
      w.client.restoreConnection();
      await w.advance(_s(5));
      expect(w.phone.status.playing, isFalse);
      expect(w.overlapped, isFalse);
    });
  });
}
