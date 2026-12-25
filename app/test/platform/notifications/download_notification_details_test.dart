// What the plugin is told for a grouped, silent or listed notification
// (task 3.29 of add-search-and-downloads).
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as fln;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/platform/notifications/flutter_local_notifier.dart';
import 'package:golpo_core/golpo_core.dart';

void main() {
  test('a later finished title: grouped, silent, Play opens the app', () {
    const n = LocalNotification(
      id: 1,
      channel: downloadFinishedChannel,
      title: 'Dracula is ready',
      body: 'Downloaded to your library',
      payload: '/player/b1',
      actions: [LocalNotificationAction(id: '/player/b1', label: 'Play')],
      groupKey: 'golpo.downloads.finished',
      silent: true,
      category: iosPlayCategory,
    );
    final android = androidDetailsOf(n);
    expect(android.channelId, 'download_finished');
    expect(android.groupKey, 'golpo.downloads.finished');
    expect(android.setAsGroupSummary, isFalse);
    expect(android.silent, isTrue);
    expect(android.onlyAlertOnce, isTrue);
    expect(android.styleInformation, isNull);
    final action = android.actions!.single;
    expect(action.id, '/player/b1');
    expect(action.title, 'Play');
    expect(action.showsUserInterface, isTrue);
    expect(action.cancelNotification, isTrue);
    final ios = darwinDetailsOf(n);
    expect(ios.threadIdentifier, 'golpo.downloads.finished');
    expect(ios.categoryIdentifier, iosPlayCategory);
    expect(ios.presentSound, isFalse);
  });

  test('a summary lists its titles in the expanded view', () {
    const n = LocalNotification(
      id: 3170,
      channel: downloadFinishedChannel,
      title: '2 audiobooks are ready',
      body: 'A, B',
      lines: ['A', 'B'],
      groupKey: 'g',
      groupSummary: true,
      silent: true,
    );
    final android = androidDetailsOf(n);
    expect(android.setAsGroupSummary, isTrue);
    final style = android.styleInformation! as fln.InboxStyleInformation;
    expect(style.lines, ['A', 'B']);
    expect(style.contentTitle, '2 audiobooks are ready');
    expect(style.htmlFormatLines, isFalse);
  });

  test('a plain notification keeps its sound and has no group', () {
    const n = LocalNotification(
      id: 2,
      channel: downloadAttentionChannel,
      title: 'Dracula needs attention',
      body: 'Sign in to the source to continue.',
    );
    final android = androidDetailsOf(n);
    expect(android.silent, isFalse);
    expect(android.groupKey, isNull);
    expect(darwinDetailsOf(n).categoryIdentifier, isNull);
  });

  test('host platforms post nothing, summaries included', () async {
    final notifier = FlutterLocalNotifier(platform: TargetPlatform.macOS);
    await notifier.show(
      const LocalNotification(
        id: 3170,
        channel: downloadFinishedChannel,
        title: 't',
        body: 'b',
        groupSummary: true,
      ),
    );
  });
}
