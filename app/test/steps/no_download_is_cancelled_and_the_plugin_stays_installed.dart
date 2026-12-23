import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';

import '../support/remove_downloads_harness.dart';

/// Usage: no download is cancelled and the plugin stays installed
Future<void> noDownloadIsCancelledAndThePluginStaysInstalled(
  WidgetTester tester,
) async {
  expect(removeScenarioDownloads.calls, isEmpty);
  expect(find.byKey(detailRemoveKey), findsOneWidget);
}
