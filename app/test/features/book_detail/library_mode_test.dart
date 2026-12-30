// The library-audiobook mode of the book detail screen (task TXT-113 of
// add-companion-texts): header, actions, chapters, states, the Companion text
// slot, accessibility at 200% text on 320 pt and goldens. Regenerate the
// goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/book_detail/library_mode_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/book_detail/library_book_providers.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/player_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';
import 'library_book_harness.dart';

const _slotKey = ValueKey('test-companion-slot');

/// The button inside the framed action [key] (the frame is wider than it).
Finder _inside(Key key) =>
    find.descendant(of: find.byKey(key), matching: find.byType(TextButton));

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('shows the header, progress and chapters', (tester) async {
    final book = await seedChapteredBook(percent: 50);
    await openLibraryBook(tester, book);
    useNarrowPhone(tester, textScale: 1, height: 1400);
    await tester.pumpAndSettle();

    expect(find.text('Dracula'), findsOneWidget);
    expect(find.text('Bram Stoker'), findsOneWidget);
    expect(find.text('3 h'), findsOneWidget);
    expect(find.text('50% listened'), findsOneWidget);
    expect(find.text('Chapters (3)'), findsOneWidget);
    expect(find.byKey(libraryBookCurrentChapterKey), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(libraryBookCurrentChapterKey),
        matching: find.textContaining('Chapter title 2'),
      ),
      findsOneWidget,
    );
    expect(find.text('Resume'), findsOneWidget);
  });

  testWidgets('a book not started offers Play and opens through the launcher', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    await openLibraryBook(
      tester,
      book,
      overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
    );

    expect(find.text('Not started'), findsOneWidget);
    await tester.tap(find.byKey(libraryBookPlayKey));
    await tester.pumpAndSettle();
    expect(testLauncher.calls, [(BookLauncherCallKind.open, book.id)]);
  });

  testWidgets('Mark finished and Reset use the library flows', (tester) async {
    final book = await seedChapteredBook(percent: 40);
    await openLibraryBook(
      tester,
      book,
      overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
    );
    useNarrowPhone(tester, textScale: 1, height: 1400);
    await tester.pumpAndSettle();

    await tester.tap(_inside(libraryBookFinishKey));
    await tester.pumpAndSettle();
    expect(find.text('Finished'), findsOneWidget);
    expect(find.text('Mark unfinished'), findsOneWidget);
    expect(find.byKey(libraryBookCurrentChapterKey), findsNothing);
  });

  testWidgets('Delete asks, then the open screen says the book is gone', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    await openLibraryBook(tester, book);
    useNarrowPhone(tester, textScale: 1, height: 1400);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(libraryBookDeleteKey));
    await tester.tap(_inside(libraryBookDeleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
    await tester.pumpAndSettle();

    expect(find.byKey(libraryBookNotFoundKey), findsOneWidget);
  });

  testWidgets('an unknown book shows the not-found state', (tester) async {
    await pumpGolpoApp(tester, location: '${AppRoutes.library}/book/nope');
    expect(find.byKey(libraryBookNotFoundKey), findsOneWidget);
    expect(find.byKey(libraryBookPlayKey), findsNothing);
  });

  testWidgets('a missing file is named and offers Find the file', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    testPlayer.missingFiles.add('a.mp3');
    await openLibraryBook(tester, book);
    useNarrowPhone(tester, textScale: 1, height: 1400);
    await tester.pumpAndSettle();

    expect(find.byKey(libraryBookFileStateKey), findsOneWidget);
    await tester.ensureVisible(find.byKey(libraryBookLocateKey));
    expect(find.byKey(libraryBookLocateKey), findsOneWidget);
    expect(find.text('Remove from library'), findsOneWidget);
  });

  testWidgets('the row menu has Details and opens the screen', (tester) async {
    await seedChapteredBook();
    await pumpGolpoApp(tester);

    await tester.tap(find.byKey(rowActionsKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(rowDetailsKey));
    await tester.pumpAndSettle();

    expect(find.byType(LibraryBookDetailScreen), findsOneWidget);
    expect(find.byKey(libraryBookPlayKey), findsOneWidget);
  });

  testWidgets('the Companion text card sits in the slot by default', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    await openLibraryBook(tester, book);
    expect(find.byKey(libraryBookSlotKey), findsOneWidget);
    expect(find.text('Companion text'), findsOneWidget);
  });

  testWidgets('a supplied slot widget sits after Play, before the chapters', (
    tester,
  ) async {
    final book = await seedChapteredBook();
    await openLibraryBook(
      tester,
      book,
      overrides: [
        libraryBookCompanionSlotProvider(book.id)
            .overrideWithValue(const Text('Companion text', key: _slotKey)),
      ],
    );

    final slot = tester.getTopLeft(find.byKey(_slotKey)).dy;
    expect(
      slot,
      greaterThan(tester.getTopLeft(find.byKey(libraryBookPlayKey)).dy),
    );
    expect(slot, lessThan(tester.getTopLeft(find.text('Chapters (3)')).dy));
    expect(find.byKey(libraryBookSlotKey), findsOneWidget);
  });

  for (final (theme, dark) in [('dark', true), ('light', false)]) {
    group('at 200% text on 320 pt, $theme theme', () {
      Future<void> audit(WidgetTester tester, String name) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$name overflows');
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(
            find.byType(MaterialApp).first,
            matchesGoldenFile('goldens/library_${name}_$theme.png'),
          );
        } finally {
          handle.dispose();
        }
      }

      Future<void> open(WidgetTester tester, LibraryBook book) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        useNarrowPhone(tester);
        await openLibraryBook(
          tester,
          book,
          overrides: [
            libraryBookCompanionSlotProvider(book.id).overrideWithValue(
              const Card(
                key: _slotKey,
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('Companion text'),
                ),
              ),
            ),
          ],
        );
      }

      testWidgets('in progress', tags: ['golden'], (tester) async {
        final book = await seedChapteredBook(percent: 50, many: true);
        await open(tester, book);
        await audit(tester, 'in_progress');
        expect(find.byKey(libraryBookPlayKey), findsOneWidget);
      });

      testWidgets('file missing', tags: ['golden'], (tester) async {
        final book = await seedChapteredBook(
          title: 'A very long title of an audiobook',
        );
        testPlayer.missingFiles.add('a.mp3');
        await open(tester, book);
        await audit(tester, 'missing');
      });

      testWidgets('not found', tags: ['golden'], (tester) async {
        useNarrowPhone(tester);
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        await pumpGolpoApp(tester, location: '${AppRoutes.library}/book/nope');
        await audit(tester, 'not_found');
      });
    });
  }
}
