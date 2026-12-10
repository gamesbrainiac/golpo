/// Real steps for the Android 13 notification permission (PLY-207): a
/// [NotificationPermissionPolicy] on the scenario's [PlaybackWorld] and a
/// [FakeNotificationPermissionPort] (the platform).
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

import 'playback_world.dart';
import 'registry.dart';

/// The permission policy of one scenario.
final class PermissionWorld {
  PermissionWorld._(this.playback) : port = FakeNotificationPermissionPort() {
    policy = NotificationPermissionPolicy(
      port: port,
      settings: playback.settings,
    );
  }

  /// The world of [ctx].
  static PermissionWorld of(ScenarioContext ctx) =>
      (ctx.state['permissionWorld'] ??= PermissionWorld._(
            PlaybackWorld.of(ctx),
          ))
          as PermissionWorld;

  /// The engine world.
  final PlaybackWorld playback;

  /// The fake platform permission.
  final FakeNotificationPermissionPort port;

  /// The policy under test.
  late final NotificationPermissionPolicy policy;

  /// What `playBook` does: start asking without waiting, then play.
  Future<void> startPlayback() async {
    unawaited(policy.askOnFirstPlay());
    await playback.play();
  }
}

PermissionWorld _p(ScenarioContext ctx) => PermissionWorld.of(ctx);

/// Registers the notification permission steps.
void registerPlaybackNotificationPermissionSteps(StepRegistry registry) {
  registry
    ..given('Android 13 and the permission was never requested', (ctx, args) {
      final p = _p(ctx);
      expect(p.port.current, NotificationPermissionStatus.denied);
      expect(p.port.requests, 0);
    })
    ..when('the user starts playback for the first time', (ctx, args) async {
      final p = _p(ctx);
      // The prompt stays open: playback must not wait for the answer.
      p.port.holdPrompt = true;
      await p.startPlayback();
      await p.playback.advance(const Duration(seconds: 3));
    })
    ..then('the permission prompt is shown once', (ctx, args) async {
      final p = _p(ctx);
      expect(p.port.requests, 1);
      expect(p.port.promptOpen, isTrue);
      expect(p.playback.state.status, PlaybackStatus.playing);
      // Playing again, also after the answer, never asks again.
      p.port.respond(NotificationPermissionStatus.granted);
      await p.playback.pause();
      await p.startPlayback();
      await pumpEventQueue();
      expect(p.port.requests, 1);
    })
    ..given('the user denied the notification permission', (ctx, args) async {
      final p = _p(ctx);
      p.port.answer = NotificationPermissionStatus.denied;
      await p.policy.askOnFirstPlay();
      expect(p.port.requests, 1);
      expect(p.port.current, NotificationPermissionStatus.denied);
    })
    ..when('a book plays in the background', (ctx, args) async {
      final p = _p(ctx);
      await p.startPlayback();
      await p.playback.advance(const Duration(minutes: 5));
    })
    ..then('audio continues and no further prompts appear during playback', (
      ctx,
      args,
    ) async {
      final p = _p(ctx);
      expect(p.playback.state.status, PlaybackStatus.playing);
      expect(p.playback.backend.status.isSounding, isTrue);
      expect(p.port.requests, 1);
      expect(p.port.promptOpen, isFalse);
    });
}
