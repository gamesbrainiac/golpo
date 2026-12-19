import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../support/bookmark_harness.dart';

/// Usage: export is disabled
Future<void> exportIsDisabled(WidgetTester tester) async {
  final item = tester.widget<PopupMenuItem<BookmarkMenuChoice>>(
    find.byKey(bookmarkExportKey),
  );
  expect(item.enabled, isFalse);
}
