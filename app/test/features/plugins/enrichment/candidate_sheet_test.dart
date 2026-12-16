// The candidate sheet and the book actions of task 8.10 of add-plugin-runtime
// (design W11). Regenerate the goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/enrichment/candidate_sheet_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/features/library/widgets/book_row.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/candidate_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/library_checks.dart';
import '../../../support/library_harness.dart';
import '../../../support/shell_harness.dart';
import '../../../theme/font_loader.dart';

Future<void> _openReview(WidgetTester tester) async {
  await seedKeptCandidates('dracula', 'Open Library');
  await openCandidateSheet(tester, 'dracula', rowReviewKey);
}

void main() {
  setUpAll(loadGolpoFonts);

  group('the book actions', () {
    testWidgets('offer Review details and Find details online', (tester) async {
      await seedKeptCandidates('dracula', 'Open Library');
      await openBookActions(tester, 'dracula');
      expect(find.byKey(rowReviewKey), findsOneWidget);
      expect(find.byKey(rowFindKey), findsOneWidget);
    });

    testWidgets('a book without kept candidates offers only Find', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      await openBookActions(tester, 'Dune');
      expect(find.byKey(rowReviewKey), findsNothing);
      expect(find.byKey(rowFindKey), findsOneWidget);
    });

    testWidgets('show Review details once a background lookup stores '
        'candidates, without the row being shown again', (tester) async {
      final book = await testLibrary.addBook('dracula');
      await ensureCandidateApp(tester);
      // The row is on screen and has read its actions: only Find so far.
      expect(find.text('dracula'), findsOneWidget);
      fakeDetails.keptBy[book.id] = threeKeptCandidates('Open Library');
      // A lookup of another book changes nothing here.
      fakeDetails.finished.add('another-book');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for dracula'));
      await tester.pumpAndSettle();
      expect(find.byKey(rowReviewKey), findsNothing);
      await tester.tapAt(const Offset(1, 1));
      await tester.pumpAndSettle();
      // The lookup of this book finishes while the Library stays shown.
      fakeDetails.finished.add(book.id);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Actions for dracula'));
      await tester.pumpAndSettle();
      expect(find.byKey(rowReviewKey), findsOneWidget);
    });

    testWidgets('offer neither while no metadata plugin is enabled', (
      tester,
    ) async {
      await seedKeptCandidates('dracula', 'Open Library');
      fakeDetails.metadataEnabled = false;
      await openBookActions(tester, 'dracula');
      expect(find.byKey(rowReviewKey), findsNothing);
      expect(find.byKey(rowFindKey), findsNothing);
      expect(find.byKey(rowEditKey), findsOneWidget);
    });

    testWidgets('offer neither while the host is not ready', (tester) async {
      await testLibrary.addBook('Dune');
      await pumpGolpoApp(
        tester,
        overrides: [
          detailsLookupPortProvider.overrideWithValue(
            const NoDetailsLookupPort(),
          ),
        ],
      );
      await tester.tap(find.byTooltip('Actions for Dune'));
      await tester.pumpAndSettle();
      expect(find.byKey(rowFindKey), findsNothing);
      expect(find.byKey(rowReviewKey), findsNothing);
    });
  });

  group('choosing', () {
    testWidgets('applies title, author and cover and closes', (tester) async {
      await _openReview(tester);
      await tester.tap(find.byKey(candidateKey('open-library/OL1')));
      await tester.pumpAndSettle();
      expect(find.byKey(candidateSheetKey), findsNothing);
      expect(
        tester.widget<BookRow>(bookRowFinder('Dracula')).author,
        'Bram Stoker',
      );
      expect(
        tester
            .widget<BookCover>(
              find.descendant(
                of: bookRowFinder('Dracula'),
                matching: find.byType(BookCover),
              ),
            )
            .imageBytes,
        testCoverBytes,
      );
      expect(fakeDetails.applied, ['open-library/OL1']);
    });

    testWidgets('a candidate without a cover keeps the book cover', (
      tester,
    ) async {
      await _openReview(tester);
      await tester.tap(find.byKey(candidateKey('open-library/OL2')));
      await tester.pumpAndSettle();
      expect(find.text("Dracula's Guest"), findsOneWidget);
      expect(
        tester
            .widget<BookCover>(
              find.descendant(
                of: bookRowFinder("Dracula's Guest"),
                matching: find.byType(BookCover),
              ),
            )
            .imageBytes,
        isNull,
      );
    });

    testWidgets('cancelling changes nothing', (tester) async {
      await _openReview(tester);
      await tester.tap(find.byKey(candidateCloseKey));
      await tester.pumpAndSettle();
      expect(find.byKey(candidateSheetKey), findsNothing);
      expect(tester.widget<BookRow>(bookRowFinder('dracula')).author, isNull);
      expect(fakeDetails.applied, isEmpty);
    });

    testWidgets('covers are only fetched through the port', (tester) async {
      await _openReview(tester);
      // The thumbnail of the one candidate with a cover address.
      expect(fakeDetails.coverRequests, ['open-library/OL1']);
    });
  });

  group('Find details online', () {
    testWidgets('lists what the lookup found', (tester) async {
      final book = await testLibrary.addBook('Dune');
      fakeDetails.lookUpResult = LookupFound(
        threeKeptCandidates('Open Library'),
      );
      expect(book.title, 'Dune');
      await openCandidateSheet(tester, 'Dune', rowFindKey);
      expect(find.byKey(candidateKey('open-library/OL3')), findsOneWidget);
    });

    testWidgets('says plainly when offline and offers another try', (
      tester,
    ) async {
      await testLibrary.addBook('Dune');
      fakeDetails.lookUpResult = const LookupFailed();
      await openCandidateSheet(tester, 'Dune', rowFindKey);
      expect(find.text(lookupFailedText), findsOneWidget);
      expect(find.byKey(candidateRetryKey), findsOneWidget);
      fakeDetails.lookUpResult = LookupFound(
        threeKeptCandidates('Open Library'),
      );
      await tester.tap(find.byKey(candidateRetryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(candidateKey('open-library/OL1')), findsOneWidget);
      await tester.tap(find.byKey(candidateCloseKey));
      await tester.pumpAndSettle();
      expect(find.byKey(candidateSheetKey), findsNothing);
    });

    testWidgets('says plainly when nothing matched', (tester) async {
      await testLibrary.addBook('Dune');
      fakeDetails.lookUpResult = const LookupEmpty();
      await openCandidateSheet(tester, 'Dune', rowFindKey);
      expect(find.text(lookupEmptyText), findsOneWidget);
      await tester.tap(find.byKey(candidateCloseKey));
      await tester.pumpAndSettle();
      expect(find.byKey(candidateSheetKey), findsNothing);
    });
  });

  group('accessibility and layout', () {
    testWidgets('each candidate is one labelled button of 44 points', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _openReview(tester);
      for (final c in threeKeptCandidates('Open Library')) {
        final finder = find.byKey(candidateKey(c.key));
        final node = tester.getSemantics(finder);
        expect(node.label, candidateSpoken(c));
        expect(node.flagsCollection.isButton, isTrue);
        expect(tester.getSize(finder).height, greaterThanOrEqualTo(44));
      }
      expect(
        tester.getSemantics(find.byKey(candidateKey('open-library/OL1'))).label,
        'Dracula, by Bram Stoker, 1897, from Open Library',
      );
      handle.dispose();
    });

    testWidgets('works at 200% text in landscape and scrolls', (tester) async {
      await seedKeptCandidates('dracula', 'Open Library');
      useDevice(tester, phone, landscape: true, textScale: 2);
      await openCandidateSheet(tester, 'dracula', rowReviewKey);
      expect(tester.takeException(), isNull);
      await tester.dragUntilVisible(
        find.byKey(candidateKey('open-library/OL3')),
        find.byKey(candidateListKey),
        const Offset(0, -100),
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(candidateKey('open-library/OL3')), findsOneWidget);
      expect(find.byKey(candidateCloseKey), findsOneWidget);
    });

    testWidgets('long plugin text is truncated, not overflowing', (
      tester,
    ) async {
      final book = await testLibrary.addBook('dracula');
      fakeDetails.keptBy[book.id] = [
        DetailCandidate(
          pluginId: 'p',
          pluginName: 'Open Library',
          candidateId: 'x',
          title: List.filled(80, 'Dracula').join(' '),
          authors: [List.filled(60, 'Stoker').join(' ')],
          year: 1897,
        ),
      ];
      useDevice(tester, phone, textScale: 2);
      await openCandidateSheet(tester, 'dracula', rowReviewKey);
      expect(tester.takeException(), isNull);
    });

    for (final (name, dark) in [('dark', true), ('light', false)]) {
      testWidgets('the sheet in $name theme', tags: ['golden'], (tester) async {
        await seedKeptCandidates('dracula', 'Open Library');
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        await openCandidateSheet(tester, 'dracula', rowReviewKey);
        // Decode the cover now: a test clock never waits for the engine.
        await tester.runAsync(
          () => precacheImage(
            MemoryImage(testCoverBytes),
            tester.element(find.byKey(candidateSheetKey)),
          ),
        );
        await tester.pump();
        expect(find.byType(Image), findsWidgets);
        await expectLater(
          find.byKey(candidateSheetKey),
          matchesGoldenFile('goldens/candidate_sheet_$name.png'),
        );
      });
    }
  });
}
