import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../support/download_notification_harness.dart';
import '../support/notification_harness.dart';

/// Usage: finished and attention notifications still follow their switches
///
/// Each shows exactly when its own switch is on (here: on).
Future<void> finishedAndAttentionNotificationsStillFollowTheirSwitches(
  WidgetTester tester,
) async {
  final switches = await appDownloadSwitches(tester);
  for (final type in [
    DownloadNotificationType.finished,
    DownloadNotificationType.attention,
  ]) {
    final on = await switches.isOn(type);
    expect(backgroundPostShown(type), on, reason: type.name);
    expect(
      testNotifier.shown.any((n) => n.body == type.name),
      on,
      reason: type.name,
    );
  }
}
