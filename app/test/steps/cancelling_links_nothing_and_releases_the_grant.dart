import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/relocate_flow.dart';

import '../support/library_harness.dart';
import '../support/linked_relocate_harness.dart';

/// Usage: cancelling links nothing and releases the grant
Future<void> cancellingLinksNothingAndReleasesTheGrant(
  WidgetTester tester,
) async {
  await tester.tap(find.byKey(relocateReadyCancelKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  linkedPicker.holdGrants!.complete();
  await tester.pumpAndSettle();
  final id = testLibrary.bookIds['Dune']!;
  final book = (await testLibrary.repository.getBook(id))!;
  expect(book.files.single.link!.documentUri, oldLinkedUri);
  expect(
    (await testDocuments.persistedGrants()).map((g) => g.uri),
    isNot(contains(newLinkedUri)),
  );
}
