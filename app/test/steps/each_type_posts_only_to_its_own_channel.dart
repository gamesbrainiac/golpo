import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/download_notification_harness.dart';
import '../support/notification_harness.dart';

/// Usage: each type posts only to its own channel
Future<void> eachTypePostsOnlyToItsOwnChannel(WidgetTester tester) async {
  final notifier = await appDownloadNotifier(tester);
  for (final type in DownloadNotificationType.values) {
    expect(
      await notifier.post(
        type,
        id: 7100 + type.index,
        title: 'Dracula',
        body: '',
      ),
      isTrue,
      reason: type.name,
    );
    expect(
      testNotifier.shown.last.channel,
      downloadChannelOf(type),
      reason: type.name,
    );
  }
  expect({for (final n in testNotifier.shown) n.channel.id}, hasLength(3));
}
