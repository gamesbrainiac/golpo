/// Real steps for the notification permission on the lock screen and the
/// accessibility of the media controls (PLY-213): the session is the
/// scenario's real [MediaSessionController] over the real engine, publishing
/// to a fake platform that models the foreground service and the
/// notification. What TalkBack and VoiceOver say from the published labels
/// is a device matter (docs/playback-device-checklist.md, checks 42, 43 and
/// 46 to 48).
library;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import 'playback_media_session_steps.dart';
import 'playback_notification_permission_steps.dart';
import 'registry.dart';

MediaSessionWorld _m(ScenarioContext ctx) => MediaSessionWorld.of(ctx);
PermissionWorld _p(ScenarioContext ctx) => PermissionWorld.of(ctx);

/// Plays Dracula (three chapters, by Bram Stoker) on Android, with Add
/// bookmark offered, and starts its session.
Future<void> _showNotification(ScenarioContext ctx) async {
  final m = _m(ctx)
    ..platform = MediaSessionPlatform.android
    ..bookmarks = true;
  await defineDraculaBook(m.playback);
  await playBookAt(m.playback, const Duration(minutes: 1));
  m.controller();
  expect(m.port().notificationShown, isTrue);
}

/// Registers the PLY-213 steps.
void registerPlaybackMediaAccessibilitySteps(StepRegistry registry) {
  registry
    // Notification permission on the lock screen.
    ..given('the notification permission is denied', (ctx, args) async {
      final p = _p(ctx);
      _m(ctx).platform = MediaSessionPlatform.android;
      p.port.answer = NotificationPermissionStatus.denied;
      await p.policy.askOnFirstPlay();
      expect(p.port.current, NotificationPermissionStatus.denied);
      expect(p.port.requests, 1);
    })
    ..given('iOS and notification permission was never granted', (ctx, args) {
      final p = _p(ctx);
      _m(ctx).platform = MediaSessionPlatform.ios;
      // iOS has no runtime permission for the media card.
      p.port.current = NotificationPermissionStatus.notRequired;
      expect(p.port.requests, 0);
    })
    ..when('a book plays and the device is locked', (ctx, args) async {
      final p = _p(ctx);
      final m = _m(ctx);
      await defineDraculaBook(p.playback);
      await p.playback.seek(const Duration(minutes: 1));
      await p.startPlayback();
      await p.playback.advance(const Duration(seconds: 3));
      m.controller(); // The session follows the engine; the lock screen shows it.
      await p.playback.advance(const Duration(minutes: 1));
    })
    ..then('the lock-screen controls still show and work for play, pause, seek '
        'and skip', (ctx, args) async {
      final p = _p(ctx);
      final m = _m(ctx);
      final port = m.port(MediaSessionPlatform.android);
      final controller = m.controller(MediaSessionPlatform.android);
      // Shown, and the foreground service (background audio) runs.
      expect(port.notificationShown, isTrue);
      expect(port.foreground, isTrue);
      expect(
        port.state!.commands,
        containsAll([
          MediaSessionCommand.pause,
          MediaSessionCommand.seek,
          MediaSessionCommand.rewind,
          MediaSessionCommand.fastForward,
        ]),
      );
      final before = p.playback.state.position;
      await controller.handle(MediaSessionCommand.fastForward);
      expect(p.playback.state.position, greaterThan(before));
      await controller.handle(MediaSessionCommand.rewind);
      await controller.handle(
        MediaSessionCommand.seek,
        position: const Duration(minutes: 2),
      );
      expect(p.playback.state.positionInChapter, const Duration(minutes: 2));
      await controller.handle(MediaSessionCommand.pause);
      expect(p.playback.state.status, PlaybackStatus.paused);
      expect(port.state!.commands, contains(MediaSessionCommand.play));
      await controller.handle(MediaSessionCommand.play);
      expect(p.playback.state.status, PlaybackStatus.playing);
      expect(port.foreground, isTrue);
      // Nothing here asked for the permission again.
      expect(p.port.requests, 1);
      expect(p.port.promptOpen, isFalse);
    })
    ..then(
      'the lock screen card works and no permission prompt is shown for it',
      (ctx, args) async {
        final p = _p(ctx);
        final m = _m(ctx);
        final port = m.port(MediaSessionPlatform.ios);
        final controller = m.controller(MediaSessionPlatform.ios);
        expect(port.notificationShown, isTrue);
        expect(
          port.state!.commands,
          containsAll([
            MediaSessionCommand.pause,
            MediaSessionCommand.seek,
            MediaSessionCommand.rewind,
            MediaSessionCommand.fastForward,
          ]),
        );
        await controller.handle(MediaSessionCommand.pause);
        expect(p.playback.state.status, PlaybackStatus.paused);
        await controller.handle(MediaSessionCommand.play);
        expect(p.playback.state.status, PlaybackStatus.playing);
        expect(p.port.requests, 0);
        expect(p.port.promptOpen, isFalse);
      },
    )
    // Labels.
    ..given('a screen reader is on and the notification is shown', (
      ctx,
      args,
    ) async {
      await _showNotification(ctx);
    })
    ..when('the actions are inspected', (ctx, args) {
      // The labels are the published controls' labels; they are read below.
      expect(_m(ctx).port().state!.controls, isNotEmpty);
    })
    ..then(
      'each has a spoken label that includes the interval for skip actions',
      (ctx, args) async {
        final m = _m(ctx);
        final labels = {
          for (final c in m.port().state!.controls) c.command: c.label,
        };
        expect(labels[MediaSessionCommand.rewind], 'Skip back 15 seconds');
        expect(
          labels[MediaSessionCommand.fastForward],
          'Skip forward 30 seconds',
        );
        for (final c in m.port().state!.controls) {
          expect(c.label.trim(), isNotEmpty, reason: '${c.command}');
        }
        // The interval follows the setting.
        await m.playback.engine.setSkipBackInterval(
          const Duration(seconds: 45),
        );
        await m.playback.engine.setSkipForwardInterval(
          const Duration(seconds: 10),
        );
        await m.playback.advance(const Duration(seconds: 1));
        final after = m.port().state!;
        expect(
          after.control(MediaSessionCommand.rewind)!.label,
          'Skip back 45 seconds',
        );
        expect(
          after.control(MediaSessionCommand.fastForward)!.label,
          'Skip forward 10 seconds',
        );
      },
    )
    ..given('a screen reader is on and the media notification is shown', (
      ctx,
      args,
    ) async {
      await _showNotification(ctx);
    })
    ..when('the add bookmark and chapter actions are inspected', (ctx, args) {
      final state = _m(ctx).port().state!;
      expect(state.control(MediaSessionCommand.addBookmark), isNotNull);
      expect(state.control(MediaSessionCommand.previousChapter), isNotNull);
      expect(state.control(MediaSessionCommand.nextChapter), isNotNull);
    })
    ..then('they read {string}, {string} and {string}', (ctx, args) {
      final state = _m(ctx).port().state!;
      expect(state.control(MediaSessionCommand.addBookmark)!.label, args[0]);
      expect(
        state.control(MediaSessionCommand.previousChapter)!.label,
        args[1],
      );
      expect(state.control(MediaSessionCommand.nextChapter)!.label, args[2]);
    })
    // Content.
    ..given('a screen reader is on', (ctx, args) async {
      await _showNotification(ctx);
    })
    ..when('the media notification is focused', (ctx, args) {
      expect(_m(ctx).port().item, isNotNull);
    })
    ..then(
      'it reads the title, chapter, author and play state as one sentence',
      (ctx, args) async {
        final m = _m(ctx);
        expect(
          mediaSessionSpokenSummary(m.port().item!, m.port().state!),
          'Dracula, Chapter 1, by Bram Stoker, playing',
        );
        await m.controller().handle(MediaSessionCommand.pause);
        expect(
          mediaSessionSpokenSummary(m.port().item!, m.port().state!),
          'Dracula, Chapter 1, by Bram Stoker, paused',
        );
      },
    );
}
