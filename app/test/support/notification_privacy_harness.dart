// Shared by the BDD steps of task 3.30 (titles-only lock screen content and
// accessible notification actions): every download surface built from a
// queue whose fields are all hostile, as the platforms receive it. The unit
// test `notification_privacy_test.dart` has the full table of hostile
// titles; this is the scenario's one realistic queue.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/platform/downloads/android_progress_notification.dart';
import 'package:golpo/platform/downloads/live_activity_channel.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';

import 'downloads_harness.dart';

/// What the account and the plugin said; none of it may show.
const privateStrings = <String>[
  'reader@mail.example',
  'Reader Account',
  'TorBox says: 42 credits left',
  'token=PRIVATE-TOKEN-1f3a',
  'plugin-private-id',
  'item-private-id',
  'code-private',
];

/// A settings store in memory (every switch on by default).
final class _Memory implements SettingsStore {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;

  @override
  Future<int?> getInt(String key) async => int.tryParse(values[key] ?? '');

  @override
  Future<void> setInt(String key, int value) => setString(key, '$value');

  @override
  Future<bool?> getBool(String key) async =>
      values[key] == null ? null : values[key] == 'true';

  @override
  Future<void> setBool(String key, bool value) => setString(key, '$value');

  @override
  Future<double?> getDouble(String key) async =>
      double.tryParse(values[key] ?? '');

  @override
  Future<void> setDouble(String key, double value) => setString(key, '$value');

  @override
  Future<void> remove(String key) async => values.remove(key);

  @override
  Future<Map<String, String>> readAll() async => Map.of(values);

  @override
  Stream<String?> watchString(String key) => Stream.value(values[key]);
}

/// One scenario of the notification privacy and labels.
final class PrivacyWorld {
  /// The scenario said the device is locked.
  bool locked = false;

  /// The notifications as the platform received them.
  final notifications = <LocalNotification>[];

  /// The Android summary and the Live Activity state as they cross the channel.
  late AndroidQueueSummary summary;
  late Map<String, Object?> summaryMap;
  late Map<String, Object?> activityMap;

  /// Every text that leaves the app, with where it is shown.
  final texts = <String>[];

  /// Builds every surface from a queue of Dracula (active, with 2 queued and
  /// a private plugin, account and message), a finished one and one that
  /// needs the sign-in.
  Future<void> showAllSurfaces() async {
    final s = DownloadsScenario();
    DownloadItem item(
      String title, {
      DownloadEntryState state = DownloadEntryState.active,
      String? reason,
      String? fix,
    }) => s.item(
      title,
      state: state,
      percent: 42,
      totalMb: 500,
      reason: reason,
      fix: fix,
      source: 'LibriVox, Reader Account reader@mail.example',
      message: 'TorBox says: 42 credits left token=PRIVATE-TOKEN-1f3a',
      errorCode: 'code-private',
      pluginId: 'plugin-private-id',
      itemId: 'item-private-id',
    );
    final queue = [
      item('Dracula'),
      item('Emma', state: DownloadEntryState.queued),
      item('Persuasion', state: DownloadEntryState.queued),
    ];
    summary = buildQueueSummary(
      queue,
      progressOn: true,
      timeLeft: (_) => const Duration(minutes: 12),
    )!;
    summaryMap = summary.toChannel();
    activityMap = buildLiveActivityState(queue)!.toChannel();

    final platform = FakeLocalNotifier();
    final notifier = LocalDownloadNotifier(
      notifier: platform,
      switches: DownloadNotificationSettings(_Memory()),
      playbackSettings: InMemoryPlaybackSettingsStore(),
    );
    final attention = item(
      'Dracula',
      state: DownloadEntryState.needsAttention,
      reason: 'auth-required',
      fix: DownloadManager.signInFix,
    );
    final finished = item('Dracula', state: DownloadEntryState.finished);
    for (final n in [
      finishedNotificationFor(finished)!,
      finishedSummaryFor(['Dracula', 'Emma']),
      attentionNotificationFor(attentionKeyOf(attention), [attention]),
    ]) {
      await notifier.post(
        n.type,
        id: n.id,
        title: n.title,
        body: n.body,
        actions: n.actions,
        payload: n.payload,
        groupKey: n.groupKey,
        groupSummary: n.groupSummary,
        silent: n.silent,
        lines: n.lines,
        category: n.category,
      );
    }
    notifications.addAll(platform.shown);
    texts
      ..addAll([
        for (final n in notifications) ...[
          n.title,
          n.body,
          ...n.lines,
          for (final a in n.actions) ...[a.label, ?a.spokenLabel],
        ],
      ])
      ..addAll([
        for (final key in ['title', 'text', 'spoken'])
          summaryMap[key]! as String,
        activityMap['title']! as String,
      ]);
  }

  /// The action of the notification whose button reads [label].
  LocalNotificationAction action(String label) => [
    for (final n in notifications)
      for (final a in n.actions)
        if (a.label == label) a,
  ].single;
}

PrivacyWorld? _world;

/// The scenario of the running test, created on first use.
PrivacyWorld get privacyWorld {
  if (_world == null) {
    _world = PrivacyWorld();
    addTearDown(() => _world = null);
  }
  return _world!;
}
