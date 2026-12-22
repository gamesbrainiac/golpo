import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/downloads/downloads_row_keys.dart';
import 'package:golpo/features/downloads/downloads_text.dart';
import 'package:material_ui/material_ui.dart';

import '../support/downloads_harness.dart';

/// Usage: the entry is marked with an icon and text, not colour alone
Future<void> theEntryIsMarkedWithAnIconAndTextNotColourAlone(
  WidgetTester tester,
) async {
  await tester.pump();
  await tester.pump();
  final id = downloadsScenario.controller.current.single.id;
  final row = find.byKey(downloadRowKey(id));
  expect(
    find.descendant(of: row, matching: find.byIcon(Icons.error_outline)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: row, matching: find.text(DownloadsText.needsAttention)),
    findsOneWidget,
  );
}
