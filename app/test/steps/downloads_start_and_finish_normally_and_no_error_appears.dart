import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:material_ui/material_ui.dart';

import '../support/live_activity_absent_harness.dart';
import '../support/player_ui_harness.dart';

/// Usage: downloads start and finish normally and no error appears
///
/// A download runs to its end in the queue, its finished notification is
/// posted, the platform was asked once and never told to start anything, and
/// no error reached the screen or the framework.
Future<void> downloadsStartAndFinishNormallyAndNoErrorAppears(
  WidgetTester tester,
) async {
  await runADownloadToTheEnd(tester);
  await tester.pumpAndSettle();
  expect(absentExtensionPlatform.calls, ['availability']);
  expect(appContainer(tester).read(liveActivityUnsupportedProvider), isTrue);
  expect(find.byType(SnackBar), findsNothing);
  expect(find.byType(AlertDialog), findsNothing);
  expect(tester.takeException(), isNull);
}
