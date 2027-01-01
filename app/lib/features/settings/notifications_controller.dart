import 'dart:async';

import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/player/sleep_timer_providers.dart';
import 'package:golpo/widgets/resume_observer.dart';
import 'package:golpo_core/golpo_core.dart';

/// What the Notifications section shows.
final class NotificationsSettings {
  /// Creates the values.
  const NotificationsSettings({
    required this.sleepTimer,
    required this.blockedBySystem,
    this.downloadProgress = true,
    this.downloadFinished = true,
    this.downloadAttention = true,
  });

  /// The "Sleep timer" switch.
  final bool sleepTimer;

  /// The "Download progress" switch.
  final bool downloadProgress;

  /// The "Download finished" switch.
  final bool downloadFinished;

  /// The "Needs attention" switch.
  final bool downloadAttention;

  /// Whether the switch of the download type [type] is on.
  bool downloadOn(DownloadNotificationType type) => switch (type) {
    DownloadNotificationType.progress => downloadProgress,
    DownloadNotificationType.finished => downloadFinished,
    DownloadNotificationType.attention => downloadAttention,
  };

  /// Whether any notification type is switched on.
  bool get anyOn =>
      sleepTimer || downloadProgress || downloadFinished || downloadAttention;

  /// A copy with the download switch of [type] set to [on].
  NotificationsSettings withDownload(
    DownloadNotificationType type, {
    required bool on,
  }) => NotificationsSettings(
    sleepTimer: sleepTimer,
    blockedBySystem: blockedBySystem,
    downloadProgress: type == DownloadNotificationType.progress
        ? on
        : downloadProgress,
    downloadFinished: type == DownloadNotificationType.finished
        ? on
        : downloadFinished,
    downloadAttention: type == DownloadNotificationType.attention
        ? on
        : downloadAttention,
  );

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

/// Looks again whether the system blocks notifications when the app comes back,
/// for example from the system settings. It asks for nothing.
final notificationsRecheckProvider = Provider.autoDispose<void>((ref) {
  final observer = ResumeObserver(() {
    if (!ref.mounted) return;
    unawaited(
      ref.read(notificationsSettingsProvider.notifier).recheckPermission(),
    );
  });
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() => WidgetsBinding.instance.removeObserver(observer));
});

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
    final blocked = await _isBlocked(store, notifications);
    final downloads = await (await ref.watch(
      downloadNotificationSettingsProvider.future,
    )).all();
    return NotificationsSettings(
      sleepTimer: on,
      blockedBySystem: blocked,
      downloadProgress: downloads[DownloadNotificationType.progress] ?? true,
      downloadFinished: downloads[DownloadNotificationType.finished] ?? true,
      downloadAttention: downloads[DownloadNotificationType.attention] ?? true,
    );
  }

  Future<bool> _isBlocked(
    PlaybackSettingsStore store,
    SleepTimerNotifications notifications,
  ) async =>
      await notifications.permission() == NotificationPermissionStatus.denied &&
      await store.notificationPermissionAsked();

  /// Reads again whether the system blocks notifications; the switches stay.
  Future<void> recheckPermission() async {
    if (state.value == null) return;
    final bool blocked;
    try {
      blocked = await _isBlocked(
        await ref.read(playbackSettingsStoreProvider.future),
        await ref.read(sleepTimerNotificationsProvider.future),
      );
    } on Object {
      return; // What was known stays.
    }
    final current = ref.mounted ? state.value : null;
    if (current == null || current.blockedBySystem == blocked) return;
    state = AsyncData(
      NotificationsSettings(
        sleepTimer: current.sleepTimer,
        blockedBySystem: blocked,
        downloadProgress: current.downloadProgress,
        downloadFinished: current.downloadFinished,
        downloadAttention: current.downloadAttention,
      ),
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
          downloadProgress: current.downloadProgress,
          downloadFinished: current.downloadFinished,
          downloadAttention: current.downloadAttention,
        ),
      );
    }
    final store = await ref.read(playbackSettingsStoreProvider.future);
    await store.setSleepTimerNotifications(on: on);
    if (!on) {
      await (await ref.read(sleepTimerNotificationsProvider.future)).cancel();
    }
  }

  /// Turns the notifications of the download type [type] on or off. Turning
  /// one off posts no more of its kind; the downloads themselves run on.
  Future<void> setDownloadType(
    DownloadNotificationType type, {
    required bool on,
  }) async {
    final current = state.value;
    if (current != null) {
      state = AsyncData(current.withDownload(type, on: on));
    }
    final settings = await ref.read(
      downloadNotificationSettingsProvider.future,
    );
    await settings.setOn(type, on: on);
    ref.read(downloadNotificationSwitchEpochProvider.notifier).changed();
  }
}
