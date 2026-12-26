// The "Download progress" switch of Settings and the iOS Live Activity (task
// 3.32 of add-search-and-downloads), over the app's own providers: turning the
// switch off ends a running activity at once, not at the next progress step.
@Timeout(Duration(seconds: 60))
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/features/settings/notifications_section.dart';

import '../../support/downloads_harness.dart';
import '../../support/live_activity_harness.dart';
import '../../support/notification_harness.dart';
import '../../support/player_ui_harness.dart';
import '../../support/shell_harness.dart';

void main() {
  testWidgets('switching "Download progress" off ends it, on starts it again', (
    tester,
  ) async {
    final s = DownloadsScenario();
    final platform = FakeLiveActivityPlatform();
    s.controller.set([s.item('Dracula', totalMb: 500, percent: 42)]);
    await pumpGolpoApp(
      tester,
      overrides: [
        liveActivityEnabledProvider.overrideWithValue(true),
        liveActivityPlatformProvider.overrideWithValue(platform),
        liveActivityQueueProvider.overrideWith((ref) async => s.controller),
      ],
    );
    final container = appContainer(tester);
    final sub = container.listen(liveActivityProvider, (_, _) {});
    addTearDown(sub.close);
    await tester.pumpAndSettle();
    expect(platform.showing, isTrue, reason: 'a moving download shows it');
    expect(platform.started.single.title, 'Dracula');

    await openNotificationSettings(tester);
    final toggle = find.byKey(downloadProgressNotificationsSwitchKey);
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // The queue sends nothing from here on: only the switch speaks.
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(platform.showing, isFalse);
    expect(platform.ends, [null], reason: 'at once, with no finished title');

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(platform.showing, isTrue);
    expect(platform.count('start'), 2);
  });
}
