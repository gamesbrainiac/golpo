import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:material_ui/material_ui.dart';

import '../support/library_checks.dart';

/// Usage: the tile of the folder {'Sci-fi'} shows the plain folder symbol
Future<void> theTileOfTheFolderShowsThePlainFolderSymbol(
  WidgetTester tester,
  String param1,
) async {
  final tile = folderRowFinder(param1);
  expect(
    find.descendant(of: tile, matching: find.byIcon(Icons.folder)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: tile, matching: find.byType(BookCover)),
    findsNothing,
  );
}
