/// Step definitions for "Output errors" (PLY-714) and the Wi-Fi loss and
/// format scenarios of "Serving local files to Cast" (PLY-711): a real engine,
/// session and coordinator over a fake Cast client and a simulated receiver
/// (see `CastWorld`). No Cast hardware is involved.
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/cast_session_world.dart';
import 'playback_world.dart';
import 'registry.dart';

const _at = Duration(minutes: 20);

void _expectAbout(Duration actual, Duration expected) => expect(
  (actual - expected).abs(),
  lessThanOrEqualTo(const Duration(seconds: 1)),
  reason: '$actual, expected about $expected',
);

/// The phone still plays the book, as before the choice, [elapsed] after
/// 20:00 (the time it went on playing while the receiver was tried).
void _expectStillOnThePhone(CastWorld w, {Duration elapsed = Duration.zero}) {
  expect(w.session.state.phase, RemoteSessionPhase.idle);
  expect(w.coordinator.current?.id, 'local:speaker');
  expect(w.phone.status.isSounding, isTrue);
  expect(w.state.status, PlaybackStatus.playing);
  _expectAbout(w.state.position, _at + elapsed);
  expect(w.receiver.isPlaying, isFalse);
  expect(w.overlapped, isFalse);
}

/// Registers the steps of the output errors, Wi-Fi loss and format scenarios.
void registerAudioOutputErrorSteps(StepRegistry registry) {
  registry
    // Output errors.
    ..given('the user picks a speaker that has just gone offline', (
      ctx,
      args,
    ) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.openPicker();
      ctx['pickRow'] = 'remote:kitchen';
    })
    ..when('the connection is attempted', (ctx, args) async {
      final w = CastWorld.of(ctx);
      // The speaker goes offline as the row is tapped: the picker's list
      // follows a moment later, so the row is still there.
      w.client.removeDevice('kitchen');
      ctx['outcome'] = await w.coordinator.select(ctx['pickRow']! as String);
      await w.settle();
    })
    ..then(
      '"Kitchen is not available" is shown and playback stays on the current output',
      (ctx, args) {
        final w = CastWorld.of(ctx);
        expect(ctx['outcome'], OutputSwitchOutcome.failed);
        expect(w.session.state.failure?.message, 'Kitchen is not available');
        expect(w.session.state.failure?.canRetry, isTrue);
        expect(w.client.calls.where((c) => c.startsWith('connect')), isEmpty);
        _expectStillOnThePhone(w);
      },
    )
    ..given('a Cast session cannot be established', (ctx, args) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.openPicker();
      ctx['pickRow'] = 'remote:kitchen';
      // The receiver never answers.
      w.client.gate = (call) async {
        if (call == 'connect') await Completer<void>().future;
      };
    })
    ..when('the attempt times out after 15 seconds', (ctx, args) async {
      final w = CastWorld.of(ctx);
      final outcome = w.coordinator.select(ctx['pickRow']! as String);
      await pumpEventQueue();
      expect(w.session.state.phase, RemoteSessionPhase.connecting);
      w.playback.clock.advance(CastSessionLimits.connectTimeout);
      ctx['outcome'] = await outcome;
      await w.settle();
    })
    ..then('an error with Retry is shown and playback continues where it was', (
      ctx,
      args,
    ) {
      final w = CastWorld.of(ctx);
      expect(ctx['outcome'], OutputSwitchOutcome.failed);
      final failure = w.session.state.failure;
      expect(failure?.kind, RemoteStartFailureKind.connectionFailed);
      expect(failure?.canRetry, isTrue);
      expect(failure?.message, contains('Kitchen'));
      _expectStillOnThePhone(w, elapsed: CastSessionLimits.connectTimeout);
    })
    ..given('"Kitchen" is playing for another app', (ctx, args) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.openPicker();
      w.client.busy.add('kitchen');
      ctx['pickRow'] = 'remote:kitchen';
    })
    ..then('a message says it is in use and the user can take over or cancel', (
      ctx,
      args,
    ) async {
      final w = CastWorld.of(ctx);
      expect(ctx['outcome'], OutputSwitchOutcome.failed);
      final failure = w.session.state.failure;
      expect(failure?.kind, RemoteStartFailureKind.busy);
      expect(failure?.message, contains('is in use'));
      expect(failure?.canTakeOver, isTrue);
      // Nothing was taken: the phone plays on until the listener decides.
      expect(w.client.calls, isNot(contains('connect:kitchen:takeover')));
      _expectStillOnThePhone(w);
      // Cancel leaves it at that.
      w.session.dismissFailure();
      expect(w.session.state.failure, isNull);
      _expectStillOnThePhone(w);
    })
    ..given('a Cast session could not be established', (ctx, args) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.openPicker();
      w.client.refuse.add('connect');
      expect(
        await w.coordinator.select('remote:kitchen'),
        OutputSwitchOutcome.failed,
      );
      expect(w.session.state.failure?.canRetry, isTrue);
      // The speaker answers from now on.
      w.client.refuse.clear();
    })
    ..when('the user chooses Retry and the speaker answers', (ctx, args) async {
      final w = CastWorld.of(ctx);
      ctx['retry'] = await w.session.retry();
      await w.settle();
    })
    ..then('the book moves to "Kitchen" at the position it had reached', (
      ctx,
      args,
    ) {
      final w = CastWorld.of(ctx);
      expect(ctx['retry'], RemoteStartOutcome.started);
      w.expectOnKitchen(playing: true);
      _expectAbout(w.speakerPosition, _at);
      _expectAbout(w.state.position, _at);
      expect(w.session.state.failure, isNull);
    })
    ..given('"Kitchen" is playing for another app and the user was told so', (
      ctx,
      args,
    ) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.openPicker();
      w.client.busy.add('kitchen');
      await w.coordinator.select('remote:kitchen');
      expect(w.session.state.failure?.canTakeOver, isTrue);
    })
    ..when('the user chooses Take over', (ctx, args) async {
      final w = CastWorld.of(ctx);
      ctx['takeOver'] = await w.session.takeOver();
      await w.settle();
    })
    ..then('the book plays on "Kitchen" from the same position', (ctx, args) {
      final w = CastWorld.of(ctx);
      expect(ctx['takeOver'], RemoteStartOutcome.started);
      w.expectOnKitchen(playing: true);
      _expectAbout(w.speakerPosition, _at);
    })
    ..given('a book is paused at 20:00 and "Kitchen" cannot be connected', (
      ctx,
      args,
    ) async {
      final w = CastWorld.of(ctx);
      await w.playOnPhone(_at);
      await w.engine.pause();
      await w.openPicker();
      w.client.refuse.add('connect');
      ctx['pickRow'] = 'remote:kitchen';
    })
    ..then('the phone stays paused at 20:00 and nothing sounds anywhere', (
      ctx,
      args,
    ) async {
      final w = CastWorld.of(ctx);
      expect(ctx['outcome'], OutputSwitchOutcome.failed);
      expect(w.session.state.failure, isNotNull);
      await w.advance(const Duration(minutes: 1));
      expect(w.state.status, PlaybackStatus.paused);
      expect(w.state.position, _at);
      expect(w.phone.status.playing, isFalse);
      expect(w.receiver.isPlaying, isFalse);
      expect(w.overlapped, isFalse);
      final saved = await w.playback.store.load(PlaybackWorld.bookId);
      expect(saved!.positionMs, _at.inMilliseconds);
    })
    // Serving local files to Cast: the phone leaves Wi-Fi.
    ..given('a local book plays on "Kitchen"', (ctx, args) async {
      await CastWorld.of(ctx).playOnKitchen(_at);
    })
    ..when('the phone leaves the Wi-Fi network', (ctx, args) async {
      final w = CastWorld.of(ctx);
      w.addresses.leaveNetwork();
      await w.settle();
    })
    ..then(
      'playback pauses with the message "Phone is no longer on the same network" and resumes on rejoining',
      (ctx, args) async {
        final w = CastWorld.of(ctx);
        expect(
          w.session.state.statusText,
          RemoteSessionState.networkLostMessage,
        );
        expect(
          w.session.state.statusText,
          'Phone is no longer on the same network',
        );
        expect(w.receiver.isPlaying, isFalse);
        expect(w.state.status, PlaybackStatus.paused);
        expect(w.phone.status.playing, isFalse);
        await w.advance(const Duration(minutes: 1));
        _expectAbout(w.state.position, _at);
        expect(w.state.status, PlaybackStatus.paused);
        w.addresses.rejoinNetwork();
        await w.settle();
        w.expectOnKitchen(playing: true);
        expect(w.session.state.statusText, isNull);
        _expectAbout(w.speakerPosition, _at);
        await w.advance(const Duration(seconds: 10));
        _expectAbout(w.state.position, _at + const Duration(seconds: 10));
      },
    )
    // Serving local files to Cast: a format the receiver cannot play.
    ..given('a file format the receiver cannot play', (ctx, args) async {
      final w = CastWorld.of(ctx, extension: 'wma');
      await w.playOnPhone(_at);
      await w.openPicker();
    })
    ..when('the user picks that receiver', (ctx, args) async {
      final w = CastWorld.of(ctx);
      ctx['outcome'] = await w.coordinator.select('remote:kitchen');
      await w.settle();
    })
    ..then(
      'it is not started, the book stays on the phone and the message names the format',
      (ctx, args) {
        final w = CastWorld.of(ctx);
        expect(ctx['outcome'], OutputSwitchOutcome.failed);
        final failure = w.session.state.failure;
        expect(failure?.kind, RemoteStartFailureKind.unsupportedFormat);
        expect(failure?.message, contains('WMA'));
        expect(failure?.canRetry, isFalse);
        // The receiver was never asked and nothing was served.
        expect(w.client.calls.where((c) => c.startsWith('connect')), isEmpty);
        expect(w.addresses.closed, 0);
        _expectStillOnThePhone(w);
      },
    );
}
