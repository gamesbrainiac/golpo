import 'package:flutter_test/flutter_test.dart';

import '../support/progress_notification_harness.dart';

/// Usage: files complete one after another
Future<void> filesCompleteOneAfterAnother(WidgetTester tester) async {
  final world = progressNotificationWorld;
  final title = world.focus!;
  for (var file = 1; file <= 12; file++) {
    world.s.clock.advance(const Duration(seconds: 1));
    await world.setQueue(tester, [
      world.s.moved(title, file * 10 * 1000000),
      ...world.rest,
    ]);
  }
}
