/// The Android 13 notification permission as the playback domain sees it,
/// and the policy for asking for it (spec "Notification permission").
library;

import 'dart:async';

import 'playback_settings_store.dart';

/// Where the notification permission stands.
enum NotificationPermissionStatus {
  /// Notifications are allowed.
  granted,

  /// Notifications are not allowed (never asked, or refused). Playback and
  /// the lock-screen controls work regardless.
  denied,

  /// The platform has no runtime permission for it (Android before 13, iOS
  /// for the media card, hosts without a platform).
  notRequired,

  /// The platform cannot answer now: Golpo was started by the media service
  /// without an activity (play on the system's resume card after the process
  /// was killed), and the prompt needs one (PLY-606). Not a refusal: nothing
  /// is recorded, and the next play with the app open asks.
  unavailable,
}

/// The platform's notification permission.
abstract interface class NotificationPermissionPort {
  /// The current status; never prompts.
  Future<NotificationPermissionStatus> status();

  /// Shows the system prompt and completes with the answer. May take as long
  /// as the user does; callers must not wait on it.
  Future<NotificationPermissionStatus> request();
}

/// Asks for the notification permission once, ever, at the first play.
///
/// **Rules.** [askOnFirstPlay] prompts only when the platform requires the
/// permission, it is not granted and it was never asked before. "Asked" is
/// saved in [settings] before the prompt is shown, so a later launch never
/// asks again, also when the app died with the prompt open or the user
/// dismissed it. Playback never waits for the answer: callers start the
/// book right away (see [askOnFirstPlay]) and it goes on when the answer is
/// a refusal. A failing port is the same as a refusal; an
/// [NotificationPermissionStatus.unavailable] one is not asked and not
/// recorded, so the prompt waits for a play with the app open.
final class NotificationPermissionPolicy {
  /// Creates the policy.
  NotificationPermissionPolicy({required this.port, required this.settings});

  /// The platform permission.
  final NotificationPermissionPort port;

  /// Where "already asked" is kept.
  final PlaybackSettingsStore settings;

  Future<NotificationPermissionStatus>? _asking;

  /// Asks if the rules say so and completes with the resulting status.
  /// Start it without awaiting before `play`: the future may not complete
  /// for as long as the prompt is open. Never throws. Concurrent calls
  /// share one prompt.
  Future<NotificationPermissionStatus> askOnFirstPlay() =>
      _asking ??= _ask().whenComplete(() => _asking = null);

  /// The current status without asking, for showing it (for example a hint
  /// that notifications are off). A failing port reads as denied.
  Future<NotificationPermissionStatus> current() => _safe(port.status);

  Future<NotificationPermissionStatus> _ask() async {
    final status = await _safe(port.status);
    if (status != NotificationPermissionStatus.denied) return status;
    if (await settings.notificationPermissionAsked()) return status;
    await settings.setNotificationPermissionAsked();
    return _safe(port.request);
  }

  Future<NotificationPermissionStatus> _safe(
    Future<NotificationPermissionStatus> Function() call,
  ) async {
    try {
      return await call();
    } on Object {
      return NotificationPermissionStatus.denied;
    }
  }
}
