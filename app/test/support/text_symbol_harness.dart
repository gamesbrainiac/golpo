import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/library_tile.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import 'library_checks.dart';
import 'library_harness.dart';

/// Links a companion text to the book with [bookId] in the test library, as a
/// finished link does (a text still converting has no row).
Future<void> linkTextTo(String bookId) => testLibrary.db
    .into(testLibrary.db.companionTexts)
    .insert(
      CompanionTextsCompanion.insert(
        id: 'text-$bookId',
        bookId: Value(bookId),
        format: 'epub',
        title: 'A text',
        sourceKind: 'device',
        size: 10,
        sha256: 'abc',
        convertedVersion: 1,
        importedAt: DateTime.utc(2026),
      ),
    );

/// Unlinks the text of the book with [bookId]; the file stays as an unlinked
/// text.
Future<void> unlinkTextOf(String bookId) =>
    (testLibrary.db.update(testLibrary.db.companionTexts)
          ..where((t) => t.bookId.equals(bookId)))
        .write(const CompanionTextsCompanion(bookId: Value(null)));

/// The text symbol on the card of the book titled [title].
Finder textSymbolOf(String title) => find.descendant(
  of: bookRowFinder(title),
  matching: find.byKey(libraryTileTextSymbolKey),
);

/// The text symbol on the card of the folder named [name].
Finder textSymbolOfFolder(String name) => find.descendant(
  of: folderRowFinder(name),
  matching: find.byKey(libraryTileTextSymbolKey),
);

/// Expects the symbol of [title]'s card to be [size] wide and high and to
/// stand [inset] from the top and the end edge of the tile (the cover is as
/// wide as the tile).
void expectTextSymbolPlace(
  WidgetTester tester,
  String title, {
  double size = libraryTileTextSymbolSize,
  double inset = libraryTileTextSymbolInset,
}) {
  final symbol = tester.getRect(textSymbolOf(title));
  final tile = tester.getRect(
    find.descendant(
      of: bookRowFinder(title),
      matching: find.byType(LibraryTile),
    ),
  );
  expect(symbol.width, moreOrLessEquals(size, epsilon: 0.01));
  expect(symbol.height, moreOrLessEquals(size, epsilon: 0.01));
  expect(symbol.top - tile.top, moreOrLessEquals(inset, epsilon: 0.01));
  expect(tile.right - symbol.right, moreOrLessEquals(inset, epsilon: 0.01));
  expect(tester.takeException(), isNull, reason: 'layout overflow');
}

/// Expects the symbol to be decoration: out of the semantics and no target.
void expectTextSymbolIsDecoration(WidgetTester tester, String title) {
  final symbol = textSymbolOf(title);
  expect(
    find.ancestor(
      of: symbol,
      matching: find.byWidgetPredicate(
        (w) => w is ExcludeSemantics && w.excluding,
      ),
    ),
    findsWidgets,
  );
  expect(
    find.ancestor(
      of: symbol,
      matching: find.byWidgetPredicate((w) => w is IgnorePointer && w.ignoring),
    ),
    findsWidgets,
  );
  expect(
    find.descendant(of: symbol, matching: find.byType(InkWell)),
    findsNothing,
  );
}

/// The spoken label of the card of the book titled [title].
String cardLabel(WidgetTester tester, String title) =>
    tester.getSemantics(bookRowFinder(title)).getSemanticsData().label;

/// The card label that the scenario's screen reader focused.
String? focusedCardLabel;

/// The title of the card that the scenario's screen reader focused.
String? focusedCardTitle;
