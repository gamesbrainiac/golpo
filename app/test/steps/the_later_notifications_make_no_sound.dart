import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/download_outcome_notifications.dart';

import '../support/notification_harness.dart';

/// Usage: the later notifications make no sound
Future<void> theLaterNotificationsMakeNoSound(WidgetTester tester) async {
  final posts = [
    for (final n in testNotifier.shown)
      if (n.groupKey == finishedNotificationGroup) n,
  ];
  final children = [
    for (final n in posts)
      if (!n.groupSummary) n,
  ];
  expect(children.first.silent, isFalse);
  expect(children.skip(1), isNotEmpty);
  expect(children.skip(1).every((n) => n.silent), isTrue);
  expect(posts.where((n) => n.groupSummary).every((n) => n.silent), isTrue);
}
