import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the Notifications section shows.
final class NotificationsSettings {
  /// Creates the values.
  const NotificationsSettings({
    required this.sleepTimer,
    required this.blockedBySystem,
  });

  /// The "Sleep timer" switch.
  final bool sleepTimer;

  /// Whether the permission was asked and refused, so the section shows the
  /// "allow in system settings" hint.
  final bool blockedBySystem;
}

/// The Notifications section's state (the switch is stored with the other
/// playback settings).
final notificationsSettingsProvider =
    AsyncNotifierProvider<
      NotificationsSettingsController,
      NotificationsSettings
    >(NotificationsSettingsController.new);

/// Reads and changes [notificationsSettingsProvider].
class NotificationsSettingsController
    extends AsyncNotifier<NotificationsSettings> {
  @override
  Future<NotificationsSettings> build() async {
    final store = await ref.watch(playbackSettingsStoreProvider.future);
    final on = await store.sleepTimerNotifications();
    final notifications = await ref.watch(
      sleepTimerNotificationsProvider.future,
    );
    final status = await notifications.permission();
    final asked = await store.notificationPermissionAsked();
    return NotificationsSettings(
      sleepTimer: on,
      blockedBySystem: status == NotificationPermissionStatus.denied && asked,
    );
  }

  /// Turns the "Sleep timer" notifications on or off. Turning them off also
  /// removes one that is showing.
  Future<void> setSleepTimer({required bool on}) async {
    final current = state.value;
    if (current != null) {
      state = AsyncData(
        NotificationsSettings(
          sleepTimer: on,
          blockedBySystem: current.blockedBySystem,
        ),
      );
    }
    final store = await ref.read(playbackSettingsStoreProvider.future);
    await store.setSleepTimerNotifications(on: on);
    if (!on) {
      await (await ref.read(sleepTimerNotificationsProvider.future)).cancel();
    }
  }
}
