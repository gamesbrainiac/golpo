import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: the app shows {'Version 1.5.0 is available'} with the notes and a Download button
Future<void> theAppShowsWithTheNotesAndADownloadButton(
  WidgetTester tester,
  String param1,
) async {
  expect(find.byKey(updateBannerKey), findsOneWidget);
  expect(find.text(param1), findsOneWidget);
  expect(find.textContaining('Chapters can be renamed'), findsOneWidget);
  expect(find.byKey(updateBannerDownloadKey), findsOneWidget);
  expect(updateUiRig.transport.requests, hasLength(1));
}
