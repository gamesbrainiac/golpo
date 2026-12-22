/// A scripted [LocalNotifier].
library;

import '../local_notifier.dart';
import '../notification_permission.dart';

/// A [LocalNotifier] for tests: nothing leaves the process. It records the
/// channels ensured, the prompts and what is on screen.
final class FakeLocalNotifier implements LocalNotifier {
  /// Creates a notifier whose permission is [current].
  FakeLocalNotifier([this.current = NotificationPermissionStatus.granted]);

  /// The permission now.
  NotificationPermissionStatus current;

  /// What a prompt answers with.
  NotificationPermissionStatus answer = NotificationPermissionStatus.granted;

  /// How many prompts were shown.
  int requests = 0;

  /// The channels created, in order (each id once).
  final List<LocalNotificationChannel> channels = [];

  /// Every notification shown, in order (updates included).
  final List<LocalNotification> shown = [];

  /// The notifications on screen now, by id.
  final Map<int, LocalNotification> active = {};

  @override
  Future<void> ensureChannel(LocalNotificationChannel channel) async {
    if (channels.every((c) => c.id != channel.id)) channels.add(channel);
  }

  @override
  Future<NotificationPermissionStatus> permissionStatus() async => current;

  @override
  Future<NotificationPermissionStatus> requestPermission() async {
    requests++;
    return current = answer;
  }

  @override
  Future<void> show(LocalNotification notification) async {
    shown.add(notification);
    active[notification.id] = notification;
  }

  @override
  Future<void> cancel(int id) async => active.remove(id);
}
