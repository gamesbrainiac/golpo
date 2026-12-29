import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_checks.dart';

/// Usage: the tile of the folder {'Sci-fi'} shows a folder symbol and the covers of {'Dune, Emma'}
Future<void> theTileOfTheFolderShowsAFolderSymbolAndTheCoversOf(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  final tile = folderRowFinder(param1);
  expect(
    find.descendant(of: tile, matching: find.byIcon(Icons.folder)),
    findsOneWidget,
  );
  final covers = find.descendant(of: tile, matching: find.byType(BookCover));
  expect([
    for (final cover in tester.widgetList<BookCover>(covers)) cover.title,
  ], param2.split(', '));
}
