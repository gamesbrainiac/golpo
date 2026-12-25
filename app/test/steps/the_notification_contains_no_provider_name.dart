import 'package:flutter_test/flutter_test.dart';

import '../support/preparing_world.dart';

/// Usage: the notification contains no provider name
Future<void> theNotificationContainsNoProviderName(WidgetTester tester) async {
  final summary = preparingWorld.notificationSummary!;
  for (final text in [summary.title, summary.text]) {
    expect(text, isNot(contains('Premiumize')));
    expect(text, isNot(contains('TorBox')));
  }
}
