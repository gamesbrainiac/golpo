import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:golpo/features/downloads/outside_app_text.dart';
import 'package:golpo_core/golpo_core.dart';

// The download notification types behind one interface (task 3.26 of
// add-search-and-downloads, design D16): the three switches, the three
// Android channels and the permission request at the first download. Posting
// the progress, finished and attention notifications is done by later tasks
// (3.27 to 3.29) through [DownloadNotifier.post]; nothing in the download
// engines posts yet.

/// The Android channel of the ongoing queue summary. Low importance: a
/// progress bar must not make a sound or a banner on every update.
const LocalNotificationChannel downloadProgressChannel =
    LocalNotificationChannel(
      id: 'download_progress',
      name: 'Download progress',
      description: 'The progress of the downloads in the queue',
    );

/// The Android channel of "Dracula is ready".
const LocalNotificationChannel downloadFinishedChannel =
    LocalNotificationChannel(
      id: 'download_finished',
      name: 'Download finished',
      description: 'A title finished downloading',
      importance: LocalNotificationImportance.normal,
    );

/// The Android channel of the downloads that need the user.
const LocalNotificationChannel downloadAttentionChannel =
    LocalNotificationChannel(
      id: 'download_attention',
      name: 'Needs attention',
      description: 'A download needs you, for example to sign in',
      importance: LocalNotificationImportance.normal,
    );

/// The channel [type] posts to, and only it.
LocalNotificationChannel downloadChannelOf(DownloadNotificationType type) =>
    switch (type) {
      DownloadNotificationType.progress => downloadProgressChannel,
      DownloadNotificationType.finished => downloadFinishedChannel,
      DownloadNotificationType.attention => downloadAttentionChannel,
    };

/// What the download pipeline asks of the system's notifications.
abstract interface class DownloadNotifier {
  /// Called when an audiobook download starts. Creates the three channels (a
  /// no-op where the platform has none) and, once ever and only when a type
  /// is on and the permission is not granted, asks for the permission.
  /// Never waits for the prompt's answer to matter: downloads run either way.
  /// Never throws.
  Future<NotificationPermissionStatus> onDownloadStarted();

  /// Posts a notification of [type] on [type]'s own channel, or nothing,
  /// silently, when the type's switch is off or the permission is not
  /// granted. Completes with whether it was posted. Never throws.
  ///
  /// [title], [body] and [lines] are plain text and must be titles and
  /// counts only (they show on the lock screen). [groupKey], [groupSummary],
  /// [silent] and [category] are as on [LocalNotification].
  Future<bool> post(
    DownloadNotificationType type, {
    required int id,
    required String title,
    required String body,
    List<LocalNotificationAction> actions = const [],
    bool ongoing = false,
    String? payload,
    String? groupKey,
    bool groupSummary = false,
    bool silent = false,
    List<String> lines = const [],
    String? category,
  });

  /// Removes the notification with [id]; never throws.
  Future<void> cancel(int id);
}

/// [DownloadNotifier] over a [LocalNotifier], the switches and the permission
/// bookkeeping shared with the sleep timer ("asked" is one flag: the platform
/// permission is one).
final class LocalDownloadNotifier implements DownloadNotifier {
  /// Creates the notifier.
  LocalDownloadNotifier({
    required this.notifier,
    required this.switches,
    required this.playbackSettings,
  });

  /// The platform.
  final LocalNotifier notifier;

  /// The three type switches.
  final DownloadNotificationSettings switches;

  /// Where "the permission was asked" is kept.
  final PlaybackSettingsStore playbackSettings;

  Future<NotificationPermissionStatus>? _starting;

  @override
  Future<NotificationPermissionStatus> onDownloadStarted() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  Future<NotificationPermissionStatus> _start() async {
    for (final type in DownloadNotificationType.values) {
      try {
        await notifier.ensureChannel(downloadChannelOf(type));
      } on Object catch (error) {
        debugPrint('Download channel not created: ${error.runtimeType}');
      }
    }
    final status = await _status();
    if (status != NotificationPermissionStatus.denied) return status;
    final anyOn = (await switches.all()).values.any((on) => on);
    if (!anyOn) return status;
    try {
      // Saved before the prompt, so a death with the prompt open, or a
      // refusal, never asks again; Settings shows a hint instead.
      if (await playbackSettings.notificationPermissionAsked()) return status;
      await playbackSettings.setNotificationPermissionAsked();
    } on Object {
      return status;
    }
    try {
      return await notifier.requestPermission();
    } on Object {
      return NotificationPermissionStatus.denied;
    }
  }

  Future<NotificationPermissionStatus> _status() async {
    try {
      return await notifier.permissionStatus();
    } on Object {
      return NotificationPermissionStatus.denied;
    }
  }

  @override
  Future<bool> post(
    DownloadNotificationType type, {
    required int id,
    required String title,
    required String body,
    List<LocalNotificationAction> actions = const [],
    bool ongoing = false,
    String? payload,
    String? groupKey,
    bool groupSummary = false,
    bool silent = false,
    List<String> lines = const [],
    String? category,
  }) async {
    if (!await switches.isOn(type)) return false;
    final status = await _status();
    if (status != NotificationPermissionStatus.granted &&
        status != NotificationPermissionStatus.notRequired) {
      return false;
    }
    final channel = downloadChannelOf(type);
    try {
      await notifier.ensureChannel(channel);
      await notifier.show(
        LocalNotification(
          id: id,
          channel: channel,
          // The one rule for what shows outside the app (OutsideAppText):
          // every text of every download notification passes here, so a
          // surface added later is covered without remembering it.
          title: OutsideAppText.line(title),
          body: OutsideAppText.line(body),
          actions: [
            for (final a in actions)
              LocalNotificationAction(
                id: a.id,
                label: OutsideAppText.line(a.label),
                opensApp: a.opensApp,
                spokenLabel: a.spokenLabel == null
                    ? null
                    : OutsideAppText.line(a.spokenLabel!),
              ),
          ],
          publicOnLockScreen: true,
          ongoing: ongoing,
          payload: payload,
          groupKey: groupKey,
          groupSummary: groupSummary,
          silent: silent,
          lines: [for (final l in lines) OutsideAppText.line(l)],
          category: category,
        ),
      );
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> cancel(int id) async {
    try {
      await notifier.cancel(id);
    } on Object {
      // Nothing to remove, or no platform.
    }
  }
}

/// A [DownloadEnqueueSink] that tells [notifier] a download starts before
/// handing each audiobook request on. Text entries post no notification, so
/// they never trigger the permission request. The notifier is fetched lazily
/// (its store opens after the first frame) and a failure never reaches the
/// enqueue.
final class NotifyingEnqueueSink implements DownloadEnqueueSink {
  /// Wraps [inner].
  const NotifyingEnqueueSink(this.inner, this.notifier);

  /// The real sink.
  final DownloadEnqueueSink inner;

  /// Resolves the notifier.
  final Future<DownloadNotifier> Function() notifier;

  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) {
    if (request.kind == DownloadKind.audiobook) {
      unawaited(_announce());
    }
    return inner.enqueue(request);
  }

  Future<void> _announce() async {
    try {
      await (await notifier()).onDownloadStarted();
    } on Object catch (error) {
      debugPrint('Download notifications not prepared: ${error.runtimeType}');
    }
  }
}
