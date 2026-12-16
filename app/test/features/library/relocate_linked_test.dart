import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/relocate_flow.dart';

import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/linked_relocate_harness.dart';

void main() {
  testWidgets('a linked row says whether the file is gone or access was '
      'removed', (tester) async {
    final handle = tester.ensureSemantics();
    await ensureMissingLinkedBookLibrary(tester);
    expect(
      tester.getSemantics(bookRowFinder('Dune')).label,
      contains('file missing, cannot be played'),
    );
    handle.dispose();
  });

  testWidgets('access removed is named for the screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await testLibrary.addLinkedBook('Dune');
    // The document is there but its grant is gone.
    testDocuments.addDocument(
      'content://docs/Dune/a.m4b',
      displayName: 'a.m4b',
      sizeBytes: 1,
    );
    await pumpLibraryForLinked(tester);
    expect(
      tester.getSemantics(bookRowFinder('Dune')).label,
      contains('access to it was removed'),
    );
    handle.dispose();
  });

  testWidgets('cancelling the picker changes nothing', (tester) async {
    await ensureMissingLinkedBookLibrary(tester);
    await chooseLocateLinked(tester, 'Dune', null);
    final id = testLibrary.bookIds['Dune']!;
    final book = (await testLibrary.repository.getBook(id))!;
    expect(book.files.single.link!.documentUri, oldLinkedUri);
    expect(find.byKey(relocateResultKey), findsNothing);
  });

  testWidgets('a pick that does not match asks first, then links', (
    tester,
  ) async {
    await ensureMissingLinkedBookLibrary(tester);
    testDocuments
      ..addDocument(
        'content://new/other.m4b',
        displayName: 'other.m4b',
        sizeBytes: 5,
      )
      ..seedGrant('content://new/other.m4b');
    await chooseLocateLinked(tester, 'Dune', ['content://new/other.m4b']);
    expect(find.byKey(relocateConfirmKey), findsOneWidget);
    await tester.tap(find.byKey(relocateConfirmUseKey));
    await tester.pumpAndSettle();
    final id = testLibrary.bookIds['Dune']!;
    final book = (await testLibrary.repository.getBook(id))!;
    expect(book.files.single.link!.documentUri, 'content://new/other.m4b');
  });
}
