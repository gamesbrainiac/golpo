// The "Also delete its text" option of the delete confirmation (add-companion-
// texts tasks 1.12 and 1.25): shown only for a book with a linked text, off by
// default, labelled and at least 44 points high.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/delete_flow.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../support/delete_checks.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';

Future<void> _linkText(String bookId) => testLibrary.db
    .into(testLibrary.db.companionTexts)
    .insert(
      CompanionTextsCompanion.insert(
        id: 'text-$bookId',
        bookId: Value(bookId),
        format: 'epub',
        title: 'Dracula',
        sourceKind: 'device',
        size: 10,
        sha256: 'abc',
        convertedVersion: 1,
        importedAt: DateTime.utc(2026),
      ),
    );

Future<List<String?>> _textLinks() async => [
  for (final r
      in await testLibrary.db.select(testLibrary.db.companionTexts).get())
    r.bookId,
];

void main() {
  testWidgets('a book without a text has no option', (tester) async {
    await testLibrary.addBook('Dune');
    await pumpLibraryForDelete(tester);
    await chooseDelete(tester, 'Dune');
    expect(find.byKey(deleteTextOptionKey), findsNothing);
  });

  testWidgets('a book with a text shows the option, off and 44 points', (
    tester,
  ) async {
    final dracula = await testLibrary.addBook('Dracula');
    await _linkText(dracula.id);
    await pumpLibraryForDelete(tester);
    await chooseDelete(tester, 'Dracula');

    final option = find.byKey(deleteTextOptionKey);
    expect(option, findsOneWidget);
    expect(
      find.descendant(of: option, matching: find.text('Also delete its text')),
      findsOneWidget,
    );
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    expect(tester.getSize(option).height, greaterThanOrEqualTo(44));
  });

  testWidgets('left off, the text stays as an unlinked text', (tester) async {
    final dracula = await testLibrary.addBook('Dracula');
    await _linkText(dracula.id);
    await pumpLibraryForDelete(tester);
    await chooseDelete(tester, 'Dracula');
    await confirmDelete(tester);

    expect(bookRowFinder('Dracula'), findsNothing);
    expect(await _textLinks(), [null]);
  });

  testWidgets('switched on, the text is deleted with the book', (tester) async {
    final dracula = await testLibrary.addBook('Dracula');
    await _linkText(dracula.id);
    await pumpLibraryForDelete(tester);
    await chooseDelete(tester, 'Dracula');
    await tester.tap(find.byKey(deleteTextOptionKey));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(find.byKey(deleteTextOptionKey)).value,
      isTrue,
    );
    await confirmDelete(tester);

    expect(bookRowFinder('Dracula'), findsNothing);
    expect(await _textLinks(), isEmpty);
  });
}
