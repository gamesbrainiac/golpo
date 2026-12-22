/// The "Sleep timer" notification type: its switch, its Android channel and
/// the first-use permission request (add-playback task 4.9).
library;

import 'local_notifier.dart';
import 'notification_permission.dart';
import 'playback_settings_store.dart';

/// The Android channel of the sleep timer's notifications. Low importance:
/// the countdown must not make a sound or a banner while someone falls
/// asleep; the user can still silence or raise it in the system settings.
const LocalNotificationChannel sleepTimerChannel = LocalNotificationChannel(
  id: 'sleep_timer',
  name: 'Sleep timer',
  description: 'The sleep timer countdown and its end',
);

/// The id of the one sleep timer notification (a new one replaces it).
const int sleepTimerNotificationId = 4090;

/// Posts the sleep timer's notifications through a [LocalNotifier], honouring
/// the "Sleep timer" switch and the permission.
///
/// **Rules.** [onTimerStarted] asks for the permission at most once, ever,
/// the first time a timer starts with the switch on and the permission not
/// granted; "asked" is saved before the prompt (shared with
/// `NotificationPermissionPolicy`, the platform permission is one), so a
/// denial is never asked again and the settings show a hint instead. Nothing
/// here prompts at launch. [post] shows nothing, silently, when the switch is
/// off or the permission is not granted, and never throws: the timer works
/// the same either way.
final class SleepTimerNotifications {
  /// Creates the notifications.
  SleepTimerNotifications({required this.notifier, required this.settings});

  /// The platform.
  final LocalNotifier notifier;

  /// Where the switch and "already asked" are kept.
  final PlaybackSettingsStore settings;

  Future<NotificationPermissionStatus>? _asking;

  /// Whether the "Sleep timer" switch is on; a failing store reads as off.
  Future<bool> enabled() async {
    try {
      return await settings.sleepTimerNotifications();
    } on Object {
      return false;
    }
  }

  /// Where the permission stands, without asking; a failing platform reads
  /// as denied.
  Future<NotificationPermissionStatus> permission() =>
      _safe(notifier.permissionStatus);

  /// Called when a timer starts: asks for the permission if the rules say so.
  /// Start it without awaiting; it may stay open as long as the prompt does.
  /// Concurrent calls share one prompt.
  Future<NotificationPermissionStatus> onTimerStarted() =>
      _asking ??= _ask().whenComplete(() => _asking = null);

  Future<NotificationPermissionStatus> _ask() async {
    final status = await permission();
    if (!await enabled()) return status;
    if (status != NotificationPermissionStatus.denied) return status;
    try {
      if (await settings.notificationPermissionAsked()) return status;
      await settings.setNotificationPermissionAsked();
    } on Object {
      return status;
    }
    return _safe(notifier.requestPermission);
  }

  /// Shows [notification] on the sleep timer channel when allowed; completes
  /// with whether it was shown.
  Future<bool> post(LocalNotification notification) async {
    if (!await enabled()) return false;
    final status = await permission();
    if (status != NotificationPermissionStatus.granted &&
        status != NotificationPermissionStatus.notRequired) {
      return false;
    }
    try {
      await notifier.ensureChannel(sleepTimerChannel);
      await notifier.show(notification);
      return true;
    } on Object {
      return false;
    }
  }

  /// Removes the sleep timer notification; never throws.
  Future<void> cancel() async {
    try {
      await notifier.cancel(sleepTimerNotificationId);
    } on Object {
      // Nothing to remove, or no platform: the timer is unaffected.
    }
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
