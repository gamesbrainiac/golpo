import 'dart:async';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeNotificationPermissionPort port;
  late InMemoryPlaybackSettingsStore settings;

  NotificationPermissionPolicy policy() =>
      NotificationPermissionPolicy(port: port, settings: settings);

  setUp(() {
    port = FakeNotificationPermissionPort();
    settings = InMemoryPlaybackSettingsStore();
  });

  test('asks at the first play and records it', () async {
    port.answer = NotificationPermissionStatus.granted;
    expect(
      await policy().askOnFirstPlay(),
      NotificationPermissionStatus.granted,
    );
    expect(port.requests, 1);
    expect(await settings.notificationPermissionAsked(), isTrue);
  });

  test('never asks twice, also after a restart and a refusal', () async {
    await policy().askOnFirstPlay();
    expect(port.requests, 1);
    // A later launch: a new policy on the same saved settings.
    final status = await policy().askOnFirstPlay();
    await policy().askOnFirstPlay();
    expect(port.requests, 1);
    expect(status, NotificationPermissionStatus.denied);
  });

  test(
    'without an activity it neither asks nor records it (PLY-606)',
    () async {
      port.current = NotificationPermissionStatus.unavailable;
      expect(
        await policy().askOnFirstPlay(),
        NotificationPermissionStatus.unavailable,
      );
      expect(port.requests, 0);
      expect(await settings.notificationPermissionAsked(), isFalse);
      // The next play with the app open asks.
      port.current = NotificationPermissionStatus.denied;
      await policy().askOnFirstPlay();
      expect(port.requests, 1);
    },
  );

  test('does not ask when granted or not required', () async {
    for (final s in [
      NotificationPermissionStatus.granted,
      NotificationPermissionStatus.notRequired,
    ]) {
      port.current = s;
      expect(await policy().askOnFirstPlay(), s);
    }
    expect(port.requests, 0);
    expect(await settings.notificationPermissionAsked(), isFalse);
  });

  test('the answer is never awaited by the caller who plays', () async {
    port.holdPrompt = true;
    final answer = policy().askOnFirstPlay();
    var completed = false;
    unawaited(answer.then((_) => completed = true));
    await pumpEventQueue();
    expect(port.promptOpen, isTrue);
    expect(completed, isFalse);
    // Even with the prompt open, the asked flag is saved: no second prompt.
    expect(await settings.notificationPermissionAsked(), isTrue);
    port.respond(NotificationPermissionStatus.denied);
    await answer;
    expect(completed, isTrue);
  });

  test('concurrent calls share one prompt', () async {
    port.holdPrompt = true;
    final p = policy();
    final a = p.askOnFirstPlay();
    final b = p.askOnFirstPlay();
    await pumpEventQueue();
    port.respond(NotificationPermissionStatus.granted);
    expect(await a, await b);
    expect(port.requests, 1);
  });

  test('a failing port counts as asked and denied, without throwing', () async {
    port.failing = true;
    expect(
      await policy().askOnFirstPlay(),
      NotificationPermissionStatus.denied,
    );
    expect(await settings.notificationPermissionAsked(), isTrue);
    expect(
      await policy().askOnFirstPlay(),
      NotificationPermissionStatus.denied,
    );
    expect(port.requests, 1);
  });

  test('current reads the status without prompting', () async {
    expect(await policy().current(), NotificationPermissionStatus.denied);
    expect(port.requests, 0);
  });
}
