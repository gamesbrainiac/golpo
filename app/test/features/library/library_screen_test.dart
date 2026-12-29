import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/app.dart';
import 'package:golpo/features/library/book_launcher_provider.dart';
import 'package:golpo/features/library/library_data.dart';
import 'package:golpo/features/library/library_folder_screen.dart';
import 'package:golpo/features/library/library_list.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/folder_row.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart' hide BookProgress;
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/library_checks.dart';
import '../../support/library_harness.dart';
import '../../support/shell_harness.dart';
import 'rows_harness.dart';

/// The titles of the book rows on screen, top to bottom, left to right.
List<String> _bookTitles(WidgetTester tester) {
  final rows = tester.widgetList<BookRow>(find.byType(BookRow)).toList();
  rows.sort((a, b) {
    final pa = tester.getTopLeft(find.byWidget(a));
    final pb = tester.getTopLeft(find.byWidget(b));
    return pa.dy != pb.dy ? pa.dy.compareTo(pb.dy) : pa.dx.compareTo(pb.dx);
  });
  return [for (final r in rows) r.title];
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(GolpoApp)));

Future<void> _openFolder(WidgetTester tester, String name) async {
  await tester.tap(folderRowFinder(name));
  await tester.pumpAndSettle();
}

void main() {
  group('empty library', () {
    testWidgets('shows the empty state and no list', (tester) async {
      await pumpGolpoApp(tester);

      expect(find.byKey(libraryEmptyStateKey), findsOneWidget);
      expect(find.byKey(libraryListKey), findsNothing);
      expect(find.byKey(libraryLoadingKey), findsNothing);
      expect(find.text('Your library is empty'), findsOneWidget);
    });

    testWidgets('a book added later replaces it live', (tester) async {
      await pumpGolpoApp(tester);
      expect(find.byKey(libraryEmptyStateKey), findsOneWidget);

      await testLibrary.addBook('Dune', author: 'Frank Herbert');
      await tester.pumpAndSettle();

      expect(find.byKey(libraryEmptyStateKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
    });
  });

  group('populated library', () {
    testWidgets('lists folders and books in display order with their data', (
      tester,
    ) async {
      final lib = testLibrary;
      await lib.addBook(
        'Dune',
        author: 'Frank Herbert',
        sourceId: 'local',
        percent: 42,
      );
      await lib.addFolder('Sci-fi');
      await lib.addBook('Emma', author: 'Jane Austen', finished: true);
      await lib.addBook('Ulysses');
      await pumpGolpoApp(tester);

      // Display order is the stored order: Dune, Sci-fi, Emma, Ulysses.
      final rows = anyLibraryRow.evaluate().map((e) => e.widget).toList();
      expect(rows.map((w) => w is BookRow ? w.title : (w as FolderRow).title), [
        'Dune',
        'Sci-fi',
        'Emma',
        'Ulysses',
      ]);

      Finder text(String row, String text) => find.descendant(
        of: bookRowFinder(row),
        matching: find.textContaining(text),
      );
      expect(text('Dune', 'Frank Herbert · local'), findsOneWidget);
      expect(text('Dune', '42%'), findsOneWidget);
      expect(text('Emma', 'Jane Austen · local'), findsOneWidget);
      expect(text('Emma', 'Done'), findsOneWidget);
      expect(text('Ulysses', 'New'), findsOneWidget);
      expect(
        find.descendant(
          of: folderRowFinder('Sci-fi'),
          matching: find.textContaining('0 books'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a book without an author shows only its source', (
      tester,
    ) async {
      await testLibrary.addBook('Anonymous');
      await pumpGolpoApp(tester);

      expect(
        find.descendant(
          of: bookRowFinder('Anonymous'),
          matching: find.text('local'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('folder rows count the books inside and the share played', (
      tester,
    ) async {
      final lib = testLibrary;
      final folder = await lib.addFolder('Sherlock');
      final inner = await lib.addFolder('Short stories', parentId: folder.id);
      await lib.addBook('A', parentId: folder.id, finished: true);
      await lib.addBook('B', parentId: inner.id);
      await pumpGolpoApp(tester);

      expect(
        find.descendant(
          of: folderRowFinder('Sherlock'),
          matching: find.text('Folder · 2 books'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: folderRowFinder('Sherlock'),
          matching: find.text('50%'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows the cover image when its file exists', (tester) async {
      testLibrary.coverFiles['Covers/dune.png'] = tinyPng;
      await testLibrary.addBook('Dune', coverPath: 'Covers/dune.png');
      await testLibrary.addBook('Emma', coverPath: 'Covers/missing.png');
      await pumpGolpoApp(tester);

      Finder fallback(String title) => find.descendant(
        of: bookRowFinder(title),
        matching: find.byKey(const ValueKey('book-cover-fallback')),
      );
      expect(fallback('Dune'), findsNothing);
      expect(
        find.descendant(
          of: bookRowFinder('Dune'),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(fallback('Emma'), findsOneWidget);
    });

    testWidgets('a book added to the repository appears without a reload', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      expect(_bookTitles(tester), ['Dune']);

      await testLibrary.addBook('Emma');
      await tester.pumpAndSettle();
      expect(_bookTitles(tester), ['Dune', 'Emma']);

      await testLibrary.repository.rename(
        (await testLibrary.repository.listChildren(null)).first.id,
        'Dune Messiah',
      );
      await tester.pumpAndSettle();
      expect(_bookTitles(tester), ['Dune Messiah', 'Emma']);
    });

    testWidgets('progress on a row follows the progress store', (tester) async {
      final book = await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester);
      expect(find.text('New'), findsOneWidget);

      await testLibrary.progress.setPosition(book.id, 1800000);
      await testLibrary.progress.flush();
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsOneWidget);
    });

    testWidgets('tapping a book calls the player seam', (tester) async {
      final dune = await testLibrary.addBook('Dune');
      await pumpGolpoApp(
        tester,
        overrides: [bookLauncherProvider.overrideWithValue(testLauncher)],
      );

      await tester.tap(bookRowFinder('Dune'));
      await tester.pumpAndSettle();
      expect(testLauncher.opened, [dune.id]);
    });

    test('one function maps a source id to its label', () {
      expect(sourceLabelFor('local'), 'local');
      expect(sourceLabelFor(null), 'local');
      expect(sourceLabelFor('  '), 'local');
      expect(
        sourceLabelFor('org.golpo.librivox', pluginName: 'LibriVox'),
        'LibriVox',
      );
      expect(
        sourceLabelFor('org.golpo.librivox'),
        removedSourceLabel,
        reason: 'the plugin is gone: a neutral word, never the id',
      );
    });

    testWidgets('a plugin book shows the plugin\'s display name, not its id', (
      tester,
    ) async {
      await testLibrary.addBook(
        'Beacon',
        author: 'J. Fassett',
        sourceId: 'org.golpo.librivox',
      );
      await pumpGolpoApp(
        tester,
        overrides: [
          installedPluginsProvider.overrideWith(
            (ref) => Stream.value([
              const InstalledPluginView(
                pluginId: 'org.golpo.librivox',
                name: 'LibriVox',
                version: '1.0.0',
                trust: PluginTrust.firstParty,
                publisher: null,
                capabilities: {},
                state: PluginUiEnabled(),
                userEnabled: true,
              ),
            ]),
          ),
        ],
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: bookRowFinder('Beacon'),
          matching: find.textContaining('J. Fassett · LibriVox'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('org.golpo.librivox'), findsNothing);
    });
  });

  group('folders', () {
    Future<void> seedNested() async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      final classics = await testLibrary.addFolder(
        'Classics',
        parentId: scifi.id,
      );
      await testLibrary.addBook('Dune', parentId: scifi.id);
      await testLibrary.addBook('Frankenstein', parentId: classics.id);
    }

    testWidgets('opening a folder shows its children under its name', (
      tester,
    ) async {
      await seedNested();
      await pumpGolpoApp(tester);

      await _openFolder(tester, 'Sci-fi');

      expect(find.text('Sci-fi'), findsOneWidget);
      expect(_bookTitles(tester), ['Dune']);
      expect(folderRowFinder('Classics'), findsOneWidget);
    });

    testWidgets('nested folders show the path and back goes up one level', (
      tester,
    ) async {
      await seedNested();
      await pumpGolpoApp(tester);

      await _openFolder(tester, 'Sci-fi');
      await _openFolder(tester, 'Classics');
      expect(find.text('Sci-fi / Classics'), findsOneWidget);
      expect(_bookTitles(tester), ['Frankenstein']);

      await tester.tap(find.byKey(libraryBackKey));
      await tester.pumpAndSettle();
      expect(find.text('Sci-fi'), findsOneWidget);
      expect(find.text('Sci-fi / Classics'), findsNothing);
      expect(_bookTitles(tester), ['Dune']);

      await tester.tap(find.byKey(libraryBackKey));
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      expect(folderRowFinder('Sci-fi'), findsOneWidget);
    });

    testWidgets('system back pops one level at a time', (tester) async {
      await seedNested();
      await pumpGolpoApp(tester);
      await _openFolder(tester, 'Sci-fi');
      await _openFolder(tester, 'Classics');

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Sci-fi'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      expect(systemPops, isEmpty);
    });

    testWidgets('folders nest to any depth', (tester) async {
      String? parent;
      for (var depth = 1; depth <= 12; depth++) {
        parent = (await testLibrary.addFolder(
          'Level $depth',
          parentId: parent,
        )).id;
      }
      await pumpGolpoApp(tester);
      for (var depth = 1; depth <= 12; depth++) {
        await _openFolder(tester, 'Level $depth');
      }
      expect(find.textContaining('Level 1 / Level 2 / '), findsOneWidget);
      expect(find.byKey(folderEmptyStateKey), findsOneWidget);
    });

    testWidgets('an empty folder shows its own empty state', (tester) async {
      await testLibrary.addFolder('Sci-fi');
      await pumpGolpoApp(tester);

      await _openFolder(tester, 'Sci-fi');

      expect(find.byKey(folderEmptyStateKey), findsOneWidget);
      expect(find.text('This folder is empty'), findsOneWidget);
      expect(find.byKey(libraryEmptyStateKey), findsNothing);
    });

    testWidgets('back returns to the parent at its scroll position', (
      tester,
    ) async {
      await testLibrary.addBooks(120);
      await testLibrary.addFolder('Last');
      await pumpGolpoApp(tester);

      // Scroll to the end: pages load on the way.
      for (var i = 0; i < 8; i++) {
        await tester.drag(
          find.byKey(libraryListKey),
          const Offset(0, -3000),
          kind: PointerDeviceKind.touch,
        );
        await tester.pumpAndSettle();
      }
      expect(folderRowFinder('Last'), findsOneWidget);
      final offset = libraryScrollOffset(tester);
      expect(offset, greaterThan(1000));

      await _openFolder(tester, 'Last');
      expect(find.byKey(folderEmptyStateKey), findsOneWidget);
      await tester.tap(find.byKey(libraryBackKey));
      await tester.pumpAndSettle();

      expect(libraryScrollOffset(tester), offset);
    });

    testWidgets('a missing folder shows not found and returns to the library', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(
        tester,
        location: libraryFolderLocation('no-such-folder'),
      );

      expect(find.byKey(folderNotFoundKey), findsOneWidget);
      expect(find.text('Folder not found'), findsOneWidget);

      await tester.tap(find.text('Back to library'));
      await tester.pumpAndSettle();
      expect(screenHeading('Library'), findsOneWidget);
      expect(bookRowFinder('Dune'), findsOneWidget);
      expect(find.byKey(folderNotFoundKey), findsNothing);
    });

    testWidgets('a book id is not a folder', (tester) async {
      final book = await testLibrary.addBook('Dune');
      await pumpGolpoApp(tester, location: libraryFolderLocation(book.id));
      expect(find.byKey(folderNotFoundKey), findsOneWidget);
    });

    testWidgets('a folder deleted while open becomes not found', (
      tester,
    ) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await testLibrary.addBook('Dune', parentId: folder.id);
      await pumpGolpoApp(tester);
      await _openFolder(tester, 'Sci-fi');
      expect(bookRowFinder('Dune'), findsOneWidget);

      await testLibrary.repository.delete(folder.id);
      await tester.pumpAndSettle();

      expect(find.byKey(folderNotFoundKey), findsOneWidget);
    });

    testWidgets('a book added to the open folder appears live', (tester) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      await pumpGolpoApp(tester);
      await _openFolder(tester, 'Sci-fi');
      expect(find.byKey(folderEmptyStateKey), findsOneWidget);

      await testLibrary.addBook('Dune', parentId: folder.id);
      await tester.pumpAndSettle();

      expect(find.byKey(folderEmptyStateKey), findsNothing);
      expect(_bookTitles(tester), ['Dune']);
    });
  });

  group('state across tabs and rotation', () {
    testWidgets('the open nested folder survives a tab switch and rotation', (
      tester,
    ) async {
      final scifi = await testLibrary.addFolder('Sci-fi');
      final classics = await testLibrary.addFolder(
        'Classics',
        parentId: scifi.id,
      );
      await testLibrary.addBook('Frankenstein', parentId: classics.id);
      useDevice(tester, tablet, landscape: true);
      await pumpGolpoApp(tester);
      await _openFolder(tester, 'Sci-fi');
      await _openFolder(tester, 'Classics');

      await tester.tap(navDestination('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(navDestination('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Sci-fi / Classics'), findsOneWidget);

      await rotateDevice(tester, landscape: false);
      expect(find.text('Sci-fi / Classics'), findsOneWidget);
      expect(_bookTitles(tester), ['Frankenstein']);
      await rotateDevice(tester, landscape: true);
      expect(find.text('Sci-fi / Classics'), findsOneWidget);

      await tester.tap(find.byKey(libraryBackKey));
      await tester.pumpAndSettle();
      expect(find.text('Sci-fi'), findsOneWidget);
    });

    testWidgets('a scrolled folder keeps its offset over a tab switch', (
      tester,
    ) async {
      final folder = await testLibrary.addFolder('Big');
      await testLibrary.addBooks(100, parentId: folder.id);
      await pumpGolpoApp(tester);
      await _openFolder(tester, 'Big');
      await tester.drag(
        find.byKey(libraryFolderListKey),
        const Offset(0, -1500),
        kind: PointerDeviceKind.touch,
      );
      await tester.pumpAndSettle();
      double offset() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(libraryFolderListKey),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      final before = offset();
      expect(before, greaterThan(0));

      await tester.tap(navDestination('Downloads'));
      await tester.pumpAndSettle();
      await tester.tap(navDestination('Library'));
      await tester.pumpAndSettle();

      expect(offset(), before);
    });
  });

  group('paging', () {
    testWidgets('a 5,000 book library builds only a window of rows', (
      tester,
    ) async {
      await testLibrary.addBooks(5000);
      await pumpGolpoApp(tester);

      expect(_container(tester).read(libraryWindowProvider(null)), 50);
      final built = find.byType(BookRow).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThanOrEqualTo(libraryPageSize));

      // Scrolling to the end of the window loads the next page, and still
      // only the rows near the viewport are built.
      for (var i = 0; i < 6; i++) {
        await tester.drag(
          find.byKey(libraryListKey),
          const Offset(0, -2500),
          kind: PointerDeviceKind.touch,
        );
        await tester.pumpAndSettle();
      }
      final window = _container(tester).read(libraryWindowProvider(null));
      expect(window, greaterThan(50));
      expect(window, lessThan(1000));
      expect(find.byType(BookRow).evaluate().length, lessThan(40));
      // The last page is never loaded for a library scrolled only this far.
      expect(bookRowFinder('Book 5000'), findsNothing);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('a short library needs no further pages', (tester) async {
      await testLibrary.addBooks(10);
      await pumpGolpoApp(tester);
      // Only the rows in view are built (they are 105 points high or more).
      expect(find.byType(BookRow), findsAtLeastNWidgets(4));
      await tester.scrollUntilVisible(
        bookRowFinder('Book 10'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(bookRowFinder('Book 10'), findsOneWidget);
    });
  });

  group('loading and errors', () {
    testWidgets('shows a loading state until the database has opened', (
      tester,
    ) async {
      final opening = Completer<LibraryDatabase>();
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(
        tester,
        settle: false,
        database: libraryDatabaseProvider.overrideWith((_) => opening.future),
      );
      await tester.pump(libraryLoadingSpinnerDelay);
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(libraryLoadingKey), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byKey(libraryEmptyStateKey), findsNothing);

      opening.complete(testLibrary.db);
      await tester.pumpAndSettle();
      expect(find.byKey(libraryLoadingKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
    });

    testWidgets('a failed open shows an error whose retry recovers', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      var attempts = 0;
      await pumpGolpoApp(
        tester,
        database: libraryDatabaseProvider.overrideWith((_) async {
          if (++attempts == 1) throw StateError('disk is full');
          return testLibrary.db;
        }),
      );

      expect(find.byKey(libraryErrorKey), findsOneWidget);
      expect(find.text('Could not open your library'), findsOneWidget);
      expect(find.byKey(libraryEmptyStateKey), findsNothing);

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(attempts, 2);
      expect(find.byKey(libraryErrorKey), findsNothing);
      expect(bookRowFinder('Dune'), findsOneWidget);
    });

    testWidgets('a folder shows the same error and retry', (tester) async {
      final folder = await testLibrary.addFolder('Sci-fi');
      var failing = false;
      await pumpGolpoApp(
        tester,
        database: libraryDatabaseProvider.overrideWith((_) async {
          if (failing) throw StateError('unreadable');
          return testLibrary.db;
        }),
        location: libraryFolderLocation(folder.id),
      );
      expect(find.byKey(folderEmptyStateKey), findsOneWidget);

      failing = true;
      _container(tester).invalidate(libraryDatabaseProvider);
      await tester.pumpAndSettle();
      expect(find.byKey(libraryErrorKey), findsOneWidget);

      failing = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(folderEmptyStateKey), findsOneWidget);
    });
  });

  group('layout', () {
    Set<int> columnLefts(WidgetTester tester) => {
      for (final e in find.byType(BookRow).evaluate())
        tester.getTopLeft(find.byWidget(e.widget)).dx.round(),
    };

    testWidgets('a phone in portrait lists two columns', (tester) async {
      await testLibrary.addBooks(12);
      await pumpGolpoApp(tester);
      expect(columnLefts(tester), hasLength(2));
    });

    testWidgets('a tablet in landscape (1280x800) lists five columns', (
      tester,
    ) async {
      useDevice(tester, tablet, landscape: true);
      await testLibrary.addBooks(30);
      await pumpGolpoApp(tester);

      expect(tester.view.physicalSize, const Size(1280, 800));
      expect(columnLefts(tester), hasLength(5));
      expectRowsLaidOutCleanly(tester);
    });

    testWidgets('a tablet in portrait lists four columns', (tester) async {
      useDevice(tester, tablet);
      await testLibrary.addBooks(12);
      await pumpGolpoApp(tester);
      expect(columnLefts(tester), hasLength(4));
    });

    for (final (name, model, landscape) in [
      ('phone portrait', phone, false),
      ('tablet landscape', tablet, true),
    ]) {
      testWidgets('200% text does not overflow on a $name', (tester) async {
        useDevice(tester, model, landscape: landscape, textScale: 2);
        final lib = testLibrary;
        await lib.addBook(
          'A Rather Long Title Of An Audiobook About Many Things',
          author: 'An Author With A Long Name Indeed',
          percent: 42,
        );
        await lib.addFolder('A Folder With A Rather Long Name Too');
        await lib.addBooks(6);
        await pumpGolpoApp(tester);

        expectRowsLaidOutCleanly(tester);
        for (final e in find.byType(BookRow).evaluate()) {
          expect(
            tester.getSize(find.byWidget(e.widget)).height,
            greaterThanOrEqualTo(44),
          );
        }
      });
    }

    testWidgets('book rows read as one labelled button', (tester) async {
      final handle = tester.ensureSemantics();
      await testLibrary.addBook('Dune', author: 'Frank Herbert', percent: 42);
      await testLibrary.addFolder('Sci-fi');
      await pumpGolpoApp(tester);

      expect(
        tester.getSemantics(bookRowFinder('Dune')).label,
        'Dune, Frank Herbert, local, 42 percent played',
      );
      expect(
        tester.getSemantics(folderRowFinder('Sci-fi')).label,
        'Sci-fi, folder, 0 books, 0 percent played',
      );
      handle.dispose();
    });

    testWidgets('fallback covers show the title initials', (tester) async {
      await testLibrary.addBook('Pride and Prejudice');
      await pumpGolpoApp(tester);
      expect(
        find.descendant(
          of: bookRowFinder('Pride and Prejudice'),
          matching: find.text('PP'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BookCover), findsOneWidget);
    });
  });

  group('routes', () {
    test('folder locations are inside the Library branch', () {
      expect(
        libraryFolderLocation('abc'),
        startsWith('${AppRoutes.library}/folder/'),
      );
    });
  });
}
