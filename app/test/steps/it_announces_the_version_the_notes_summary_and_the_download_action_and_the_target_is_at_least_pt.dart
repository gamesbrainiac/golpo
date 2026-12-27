import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/updates/update_banner.dart';

import '../support/update_ui_harness.dart';

/// Usage: it announces the version, the notes summary and the Download action, and the target is at least {44} pt
Future<void>
itAnnouncesTheVersionTheNotesSummaryAndTheDownloadActionAndTheTargetIsAtLeastPt(
  WidgetTester tester,
  num param1,
) async {
  final banner = find.bySemanticsLabel(
    RegExp(r'Version 1\.5\.0 is available\. .*Chapters can be renamed'),
  );
  expect(banner, findsOneWidget);
  final download = tester.getSemantics(find.byKey(updateBannerDownloadKey));
  expect(download.label, 'Download version 1.5.0');
  expect(download.getSemanticsData().flagsCollection.isButton, isTrue);
  final size = tester.getSize(find.byKey(updateBannerDownloadKey));
  expect(size.width, greaterThanOrEqualTo(param1));
  expect(size.height, greaterThanOrEqualTo(param1));
  updateSemantics.dispose();
}
