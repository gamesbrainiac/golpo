/// Local notifications as the playback domain sees them (add-playback task
/// 4.9): a port the sleep timer posts through, so no plugin type reaches the
/// domain and tests run with a fake.
library;

import 'notification_permission.dart';

/// How loud a notification channel is. Android keeps the user's own choice
/// per channel; this is only the importance it is created with.
enum LocalNotificationImportance {
  /// Shown in the shade without sound or a heads-up banner.
  low,

  /// Makes a sound.
  normal,
}

/// An Android notification channel (ignored where the platform has none).
final class LocalNotificationChannel {
  /// Creates a channel description.
  const LocalNotificationChannel({
    required this.id,
    required this.name,
    required this.description,
    this.importance = LocalNotificationImportance.low,
  });

  /// The stable id. Never change one once shipped: Android keeps the user's
  /// settings per id.
  final String id;

  /// The name shown in the system notification settings.
  final String name;

  /// The description shown in the system notification settings.
  final String description;

  /// The importance the channel is created with.
  final LocalNotificationImportance importance;
}

/// A button on a notification.
final class LocalNotificationAction {
  /// Creates an action.
  const LocalNotificationAction({
    required this.id,
    required this.label,
    this.opensApp = true,
    this.spokenLabel,
  });

  /// What the app is told when the action is tapped.
  final String id;

  /// The button's text.
  final String label;

  /// What a screen reader says for the button when it is longer than
  /// [label] ("Pause Dracula" for "Pause"). The platforms read the button's
  /// own text, so a platform adapter shows this as the button's text; null
  /// means [label] says it all.
  final String? spokenLabel;

  /// Whether a tap brings the app to the front (the default). False: the
  /// action is handled in the background, the app stays where it is, and it
  /// arrives on [LocalNotifier.taps] with [LocalNotificationTap.inBackground]
  /// set, so a link router must not act on it.
  final bool opensApp;
}

/// A notification. Text is plain: it is never parsed as markup, so nothing a
/// book supplies can add any.
final class LocalNotification {
  /// Creates a notification.
  const LocalNotification({
    required this.id,
    required this.channel,
    required this.title,
    required this.body,
    this.actions = const [],
    this.ongoing = false,
    this.payload,
    this.groupKey,
    this.groupSummary = false,
    this.silent = false,
    this.lines = const [],
    this.category,
    this.passive = false,
    this.publicOnLockScreen = false,
  });

  /// Whether the whole notification may show on a locked screen (Android
  /// `VISIBILITY_PUBLIC`). Only for content that is titles, counts and fixed
  /// words (download notifications); the default leaves the system's choice.
  final bool publicOnLockScreen;

  /// Notifications with the same key are shown together (Android group, iOS
  /// thread); null for none.
  final String? groupKey;

  /// Whether this is the summary of its [groupKey] group. Platforms that
  /// group by themselves (iOS) do not show a summary at all.
  final bool groupSummary;

  /// Whether it is shown without sound or vibration (a later one of a burst).
  final bool silent;

  /// Plain lines of the expanded view (titles of a group), shown under the
  /// title where the platform has such a view.
  final List<String> lines;

  /// Where buttons must be declared ahead (iOS), the id of the declared set
  /// of buttons this notification shows; null for none there.
  final String? category;

  /// Whether it is delivered quietly where the platform has delivery levels
  /// (iOS passive: no banner, no screen wake, no badge), for what needs no
  /// attention at once.
  final bool passive;

  /// The notification's id; showing the same id again updates it.
  final int id;

  /// The channel it belongs to.
  final LocalNotificationChannel channel;

  /// The headline, plain text.
  final String title;

  /// The body, plain text.
  final String body;

  /// The buttons, at most three are shown.
  final List<LocalNotificationAction> actions;

  /// Whether the user cannot swipe it away.
  final bool ongoing;

  /// Handed back when the notification or an action is tapped.
  final String? payload;
}

/// The user tapped a notification or one of its buttons.
///
/// Both values are text this app posted earlier, but they come back through
/// the operating system: treat them as untrusted input.
final class LocalNotificationTap {
  /// Creates a tap.
  const LocalNotificationTap({
    this.payload,
    this.actionId,
    this.inBackground = false,
  });

  /// The notification's [LocalNotification.payload].
  final String? payload;

  /// The tapped button's [LocalNotificationAction.id]; null or empty for a
  /// tap on the notification's body.
  final String? actionId;

  /// Whether this is a button that opted out of opening the app
  /// ([LocalNotificationAction.opensApp] false). It is handled where it
  /// arrives and never navigates anywhere.
  final bool inBackground;
}

/// The platform's local notifications.
///
/// Implementations never prompt by themselves: [requestPermission] is the
/// only place a prompt can appear, and callers decide when.
abstract interface class LocalNotifier {
  /// Creates [channel] when the platform has channels and it does not exist
  /// yet. Safe to call before every post.
  Future<void> ensureChannel(LocalNotificationChannel channel);

  /// The permission now; never prompts.
  Future<NotificationPermissionStatus> permissionStatus();

  /// Shows the system prompt where the platform has one and completes with
  /// the answer.
  Future<NotificationPermissionStatus> requestPermission();

  /// Shows the notification, or updates the one with the same id.
  Future<void> show(LocalNotification notification);

  /// Removes the notification with [id]; nothing happens when there is none.
  Future<void> cancel(int id);

  /// Taps on notifications and their buttons while the app runs. Nothing is
  /// delivered until [launchTap] has been called once (that is what makes the
  /// platform start reporting taps).
  Stream<LocalNotificationTap> get taps;

  /// The tap that started the app, if the app was started by one; call once
  /// at start. Never prompts. Completes with null where there are no
  /// notifications.
  Future<LocalNotificationTap?> launchTap();
}
