// Shared by the download notification settings test and its BDD steps (task
// 3.26 of add-search-and-downloads): the three switches in Settings, the
// notifier over the test app's fake local notifier, and a first download
// started through the same sink the app wires.
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart' show Key;

import 'notification_harness.dart';
import 'player_ui_harness.dart';
import 'shell_harness.dart';

/// The three download switches and the title each reads as.
const downloadSwitches = <(Key, String, DownloadNotificationType)>[
  (
    downloadProgressNotificationsSwitchKey,
    'Download progress',
    DownloadNotificationType.progress,
  ),
  (
    downloadFinishedNotificationsSwitchKey,
    'Download finished',
    DownloadNotificationType.finished,
  ),
  (
    downloadAttentionNotificationsSwitchKey,
    'Needs attention',
    DownloadNotificationType.attention,
  ),
];

/// The key of the switch of [type].
Key downloadSwitchKey(DownloadNotificationType type) =>
    downloadSwitches.firstWhere((s) => s.$3 == type).$1;

/// Scrolls the switch [key] of the Notifications section into view.
Future<void> showNotificationSwitch(WidgetTester tester, Key key) async {
  await openNotificationSettings(tester);
  await tester.scrollUntilVisible(
    find.byKey(key),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// Whether the switch [key] reads as on.
bool notificationSwitchIsOn(WidgetTester tester, Key key) =>
    spokenText(nodeOf(tester, key)).endsWith(', on');

/// The app's download notifier (over the test's fake local notifier).
Future<DownloadNotifier> appDownloadNotifier(WidgetTester tester) async {
  await ensureGolpoApp(tester);
  return appContainer(tester).read(downloadNotifierProvider.future);
}

/// The settings behind the three switches.
Future<DownloadNotificationSettings> appDownloadSwitches(
  WidgetTester tester,
) async {
  await ensureGolpoApp(tester);
  return appContainer(tester).read(downloadNotificationSettingsProvider.future);
}

/// Starts a download of [kind] through the sink the app wires (the
/// notifying one), and lets what it started finish.
Future<DownloadEnqueueSink> startDownload(
  WidgetTester tester, {
  DownloadKind kind = DownloadKind.audiobook,
}) async {
  await ensureGolpoApp(tester);
  final container = appContainer(tester);
  final sink = NotifyingEnqueueSink(
    FakeDownloadSink(),
    () => container.read(downloadNotifierProvider.future),
  );
  await sink.enqueue(
    DownloadRequest(
      pluginId: 'org.golpo.test',
      itemId: 'dracula-${kind.name}',
      title: 'Dracula',
      kind: kind,
      descriptor: DownloadDescriptor(
        files: [
          DownloadFile(
            url: Uri.https('files.example', '/dracula.mp3'),
            sizeBytes: 1000,
            mimeType: 'audio/mpeg',
          ),
        ],
      ),
    ),
  );
  // The announcement is not awaited by the enqueue: let it run.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  return sink;
}

/// The type whose switch a scenario names ("Download progress", ...).
DownloadNotificationType downloadTypeNamed(String name) {
  for (final (_, title, type) in downloadSwitches) {
    if (title == name) return type;
  }
  throw ArgumentError('No download notification type named "$name"');
}

/// What a background download tried to post, by type, in the running test.
final Map<DownloadNotificationType, bool> _posted = {};

/// How many permission prompts had appeared when the scenario's app was
/// launched (set by the Given step that launches it; null before).
int? promptsAtLaunch;

void resetDownloadNotificationState() {
  _posted.clear();
  promptsAtLaunch = null;
}

/// A download runs in the background: it starts through the app's sink, and
/// then the progress, finished and attention notifications are each posted
/// through the app's notifier, as the engines will (tasks 3.27 to 3.29). The
/// notifier alone decides, from the switches and the permission, which show.
Future<void> runBackgroundDownload(WidgetTester tester) async {
  addTearDown(resetDownloadNotificationState);
  await startDownload(tester);
  final notifier = await appDownloadNotifier(tester);
  for (final type in DownloadNotificationType.values) {
    _posted[type] = await notifier.post(
      type,
      id: 7000 + type.index,
      title: 'Dracula',
      body: type.name,
    );
  }
}

/// Whether the background download's post of [type] was shown.
bool backgroundPostShown(DownloadNotificationType type) =>
    _posted[type] ?? (throw StateError('No background download ran'));
