@Tags(['bookmarks'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/bookmark_sheet.dart';
import 'package:golpo/features/player/bookmark_text.dart';

import '../../support/bookmark_harness.dart';
import '../../theme/font_loader.dart';

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('the options menu is a 44 point target with a label', (
    tester,
  ) async {
    await ensureBookmarkApp(tester);
    await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    final size = tester.getSize(find.byKey(bookmarkMenuKey));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(find.byTooltip(bookmarkMenuLabel), findsOneWidget);
  });

  testWidgets('export is disabled while the book has no bookmarks', (
    tester,
  ) async {
    await ensureBookmarkApp(tester);
    await loadBookWithoutBookmarks(tester);
    await openBookmarkSheet(tester);
    await openBookmarkMenu(tester);
    expect(find.text(bookmarkExportLabel), findsOneWidget);
    await tester.tap(find.byKey(bookmarkExportKey));
    await tester.pumpAndSettle();
    expect(bookmarkShare.shared, isEmpty);
  });

  testWidgets('export shares every bookmark in order, the title as subject', (
    tester,
  ) async {
    await ensureBookmarkApp(tester);
    final service = await loadBookWithoutBookmarks(tester);
    await addBookmark(
      tester,
      service,
      const Duration(minutes: 5),
      note: 'Great quote',
    );
    await addBookmark(tester, service, const Duration(minutes: 10), auto: true);
    await openBookmarkSheet(tester);
    await openBookmarkMenu(tester);
    await tester.tap(find.byKey(bookmarkExportKey));
    await tester.pumpAndSettle();

    expect(bookmarkShare.shared, hasLength(1));
    final (text, subject) = bookmarkShare.shared.single;
    expect(subject, 'Dune');
    expect(text, 'Dune\n\n5:00 - Opening - Great quote\n10:00 - Opening\n');
  });
}
