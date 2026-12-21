import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../support/search_harness.dart';

/// Usage: it lists {'Mock Store'} with the domain {'catalogue.example.org'}
Future<void> itListsWithTheDomain(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final sheet = find.byKey(searchSourcesSheetKey);
  expect(
    find.descendant(of: sheet, matching: find.text(param1)),
    findsOneWidget,
  );
  final domains = tester.widget<Text>(
    find.byKey(searchSourceDomainsKey(sourceIdOf(param1))),
  );
  expect(domains.data, param2);
}
