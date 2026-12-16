import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/relocate_flow.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';

import '../../../support/library_harness.dart';
import '../../../support/linked_relocate_harness.dart';
import '../../../support/relocate_harness.dart';

/// "Find the file" on the missing linked book "Dune", the picker having
/// closed with the new file while its grant check is still pending.
Future<Completer<void>> _pickAndHold(WidgetTester tester) async {
  await ensureMissingLinkedBookLibrary(tester);
  testDocuments
    ..addDocument(newLinkedUri, displayName: 'dune.m4b', sizeBytes: 1000)
    ..seedGrant(newLinkedUri);
  final gate = linkedPicker.holdGrants = Completer<void>();
  linkedPicker.nextDocuments = [newLinkedUri];
  await openRowActions(tester, 'Dune');
  await tester.tap(find.byKey(rowLocateKey));
  // Not pumpAndSettle: the "Getting ready" bar animates.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  return gate;
}

void main() {
  testWidgets('Find the file shows Getting ready while the grant check is '
      'pending', (tester) async {
    final gate = await _pickAndHold(tester);
    expect(find.byKey(relocateReadyKey), findsOneWidget);
    expect(find.textContaining('Getting ready'), findsWidgets);
    final id = testLibrary.bookIds['Dune']!;
    var book = (await testLibrary.repository.getBook(id))!;
    expect(book.files.single.link!.documentUri, oldLinkedUri);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(relocateReadyKey), findsNothing);
    book = (await testLibrary.repository.getBook(id))!;
    expect(book.files.single.link!.documentUri, newLinkedUri);
  });

  testWidgets('Cancel while Getting ready links nothing and gives the grant '
      'back', (tester) async {
    final gate = await _pickAndHold(tester);
    await tester.tap(find.byKey(relocateReadyCancelKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(relocateReadyKey), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    final id = testLibrary.bookIds['Dune']!;
    final book = (await testLibrary.repository.getBook(id))!;
    expect(book.files.single.link!.documentUri, oldLinkedUri);
    expect(
      (await testDocuments.persistedGrants()).map((g) => g.uri),
      isNot(contains(newLinkedUri)),
    );
  });
}
