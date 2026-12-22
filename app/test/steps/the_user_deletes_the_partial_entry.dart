import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row.dart';
import 'package:golpo/features/downloads/downloads_text.dart';

import '../support/downloads_harness.dart';

/// Usage: the user deletes the partial entry
///
/// Deleting a partial entry is its row's Cancel, confirmed in the existing
/// dialog ("Cancel download"), which deletes the partial data.
Future<void> theUserDeletesThePartialEntry(WidgetTester tester) async {
  final s = downloadsScenario;
  await openDownloadsTab(tester);
  final item = s.controller.current.single;
  s.controller.inProgressBeforeDelete = item.bytesDone;
  await tester.tap(find.byKey(downloadControlKey(item.id, 'cancel')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(DownloadsText.cancelDownload));
  await tester.pumpAndSettle();
  expect(s.controller.calls, contains('cancel:${item.id}'));
}
