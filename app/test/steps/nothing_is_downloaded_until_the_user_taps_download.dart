import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: nothing is downloaded until the user taps Download
Future<void> nothingIsDownloadedUntilTheUserTapsDownload(
  WidgetTester tester,
) async {
  final rig = updateUiRig;
  // Announced, and the only request so far is the lookup of the release.
  expect(find.byKey(updateBannerDownloadKey), findsOneWidget);
  expect(rig.transport.requests, hasLength(1));
  expect(rig.launcher.opened, isEmpty);

  await tester.tap(find.byKey(updateBannerDownloadKey));
  await tester.pumpAndSettle();
  expect(rig.launcher.opened, [
    Uri.parse('${updateDownload150}golpo-open-1.5.0-arm64-v8a.apk'),
  ]);
}
