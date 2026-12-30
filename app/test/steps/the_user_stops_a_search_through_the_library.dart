import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';

import '../support/candidate_harness.dart';
import '../support/library_harness.dart';

/// Usage: the user stops a search through the library
///
/// While the second of three books is being looked up.
Future<void> theUserStopsASearchThroughTheLibrary(WidgetTester tester) async {
  for (final title in ['Dune', 'Emma', 'Ulysses']) {
    await testLibrary.addBook(title);
  }
  await openLibrarySearch(tester);
  await tester.tap(find.byKey(detailsSearchStartKey));
  await tester.pump();
  await tester.pump();
  expect(fakeDetails.searched, hasLength(1));
  final second = fakeDetails.gate = Completer<void>();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump();
  expect(fakeDetails.searched, hasLength(2));
  await tester.tap(find.byKey(detailsSearchStopKey));
  second.complete();
  await pumpDetailsSearch(tester);
}
