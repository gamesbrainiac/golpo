// "Find missing details" (complete-book-details task 3.2). Regenerate the
// goldens from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/enrichment/details_search_test.dart
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/library_book_detail_screen.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/library/library_screen.dart';
import 'package:golpo/features/library/selection/selection_bar.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_lookup_port.dart';
import 'package:golpo/features/plugins/enrichment/details_search.dart';
import 'package:golpo/features/plugins/enrichment/details_search_sheet.dart';
import 'package:golpo/features/plugins/enrichment/details_search_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart'
    show BookLookup, BookLookupOutcome;
import 'package:material_ui/material_ui.dart';

import '../../../support/candidate_harness.dart';
import '../../../support/device_fixtures.dart';
import '../../../support/library_harness.dart';
import '../../../support/selection_checks.dart';
import '../../../support/shell_harness.dart';
import '../../../theme/font_loader.dart';

const _failed = BookLookup(BookLookupOutcome.failed);
const _filled = BookLookup(BookLookupOutcome.filled);

BookLookup _wait(Duration time) =>
    BookLookup.wait((pluginId: 'open-library', time: time));

Future<List<String>> _seed(int count) async => [
  for (var i = 1; i <= count; i++) (await testLibrary.addBook('Book $i')).id,
];

List<String> get _searched => [for (final s in fakeDetails.searched) s.$1];

Future<Map<String, String>> _stored() async {
  final all = await DriftSettingsStore(testLibrary.db).readAll();
  return {
    for (final e in all.entries)
      if (e.key.startsWith('details.search.')) e.key: e.value,
  };
}

DetailsSearchState _state(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(LibraryScreen, skipOffstage: false)),
).read(detailsSearchProvider);

Future<void> _restart(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
  await pumpGolpoApp(tester, overrides: candidateOverrides());
  await pumpDetailsSearch(tester);
}

void main() {
  setUpAll(loadGolpoFonts);

  testWidgets('nothing is looked up before the user starts it', (tester) async {
    await _seed(2);
    await openLibrarySearch(tester);
    expect(find.text(DetailsSearchText.what(2)), findsOneWidget);
    expect(find.text(DetailsSearchText.sent(2)), findsOneWidget);
    expect(find.text('Open Library'), findsOneWidget);
    await tester.tap(find.byKey(detailsSearchCloseKey));
    await pumpDetailsSearch(tester);
    expect(_searched, isEmpty);
    expect(await _stored(), isEmpty);
    expect(find.byKey(detailsSearchStripKey), findsNothing);
  });

  testWidgets('without a plugin it says so and leads to the plugins', (
    tester,
  ) async {
    await _seed(1);
    fakeDetails.sourcePlugins = [];
    await openLibrarySearch(tester);
    expect(find.text(DetailsSearchText.noSource), findsOneWidget);
    expect(find.byKey(detailsSearchStartKey), findsNothing);
    expect(find.byKey(detailsSearchPluginsKey), findsOneWidget);
  });

  testWidgets('the whole library includes the books in folders', (
    tester,
  ) async {
    final top = await testLibrary.addBook('Dune');
    final folder = await testLibrary.addFolder('Classics');
    final inside = await testLibrary.addBook('Emma', parentId: folder.id);
    await searchWholeLibrary(tester);
    expect(_searched, unorderedEquals([top.id, inside.id]));
    expect(find.text(DetailsSearchText.filled(2)), findsOneWidget);
  });

  testWidgets('a selection leaves selection mode once started', (tester) async {
    final ids = await _seed(2);
    await ensureCandidateApp(tester);
    await longPressRow(tester, 'Book 2');
    await tester.tap(find.byKey(selectionFindDetailsKey));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(detailsSearchStartKey));
    await pumpDetailsSearch(tester);
    expect(_searched, [ids[1]]);
    expect(find.byKey(selectionBarKey), findsNothing);
  });

  testWidgets('one book is looked up from its details screen', (tester) async {
    final ids = await _seed(2);
    await pumpGolpoApp(
      tester,
      location: libraryBookLocation(ids.first),
      overrides: candidateOverrides(),
    );
    final button = find.byKey(libraryBookFindDetailsKey);
    await tester.scrollUntilVisible(
      button,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text(DetailsSearchText.what(1)), findsOneWidget);
    await tester.tap(find.byKey(detailsSearchStartKey));
    await pumpDetailsSearch(tester);
    expect(_searched, [ids.first]);
    expect(find.text(DetailsSearchText.filled(1)), findsOneWidget);
  });

  testWidgets('it waits as long as a plugin asks and then asks again', (
    tester,
  ) async {
    final ids = await _seed(2);
    fakeDetails.missingBy[ids[0]] = [
      _wait(const Duration(minutes: 10)),
      _filled,
    ];
    await searchWholeLibrary(tester);
    expect(
      find.textContaining('Open Library asked Golpo to wait'),
      findsOneWidget,
    );
    await tester.pump(const Duration(minutes: 9));
    expect(_searched, [ids[0]]);
    await tester.pump(const Duration(minutes: 1));
    await pumpDetailsSearch(tester);
    expect(_searched, [ids[0], ids[0], ids[1]]);
    expect(find.text(DetailsSearchText.filled(2)), findsOneWidget);
  });

  testWidgets('a wait can be stopped, and going on asks again', (tester) async {
    final ids = await _seed(1);
    fakeDetails.missingBy[ids[0]] = [_wait(const Duration(hours: 1)), _filled];
    await searchWholeLibrary(tester);
    await tester.tap(find.byKey(detailsSearchStopKey));
    await pumpDetailsSearch(tester);
    expect(find.text(DetailsSearchText.stoppedTitle), findsOneWidget);
    await tester.pump(const Duration(hours: 2));
    expect(_searched, hasLength(1));
    await tester.tap(find.byKey(detailsSearchGoOnKey));
    await pumpDetailsSearch(tester);
    expect(_searched, hasLength(2));
    expect(find.text(DetailsSearchText.finishedTitle), findsOneWidget);
  });

  testWidgets('a plugin that only ever asks to wait is left out', (
    tester,
  ) async {
    final ids = await _seed(1);
    fakeDetails.missingBy[ids[0]] = [_wait(const Duration(seconds: 1))];
    await searchWholeLibrary(tester);
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < detailsSearchMaxWaits + 1; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await pumpDetailsSearch(tester);
    expect(_searched, hasLength(detailsSearchMaxWaits + 1));
    expect(
      find.text(DetailsSearchText.leftOut('Open Library')),
      findsOneWidget,
    );
    expect(_state(tester).stop, DetailsSearchStop.noSource);
  });

  testWidgets('it goes on after a restart, with the same plugins', (
    tester,
  ) async {
    final ids = await _seed(3);
    fakeDetails.missingBy[ids[1]] = [_wait(const Duration(hours: 1)), _filled];
    await searchWholeLibrary(tester);
    expect(_searched, [ids[0], ids[1]]);
    // Installed after the user was told who is asked.
    fakeDetails.sourcePlugins = [
      ...fakeDetails.sourcePlugins,
      (id: 'later', name: 'Later'),
    ];
    await _restart(tester);
    expect(_searched, [ids[0], ids[1], ids[1], ids[2]]);
    expect(fakeDetails.searched.last.$2, {'open-library'});
    expect(_state(tester).phase, DetailsSearchPhase.finished);
    expect(find.byKey(detailsSearchStripKey), findsOneWidget);
  });

  testWidgets('a search the user stopped stays stopped after a restart', (
    tester,
  ) async {
    final ids = await _seed(2);
    fakeDetails.missingBy[ids[0]] = [_wait(const Duration(hours: 1)), _filled];
    await searchWholeLibrary(tester);
    await tester.tap(find.byKey(detailsSearchStopKey));
    await pumpDetailsSearch(tester);
    await _restart(tester);
    expect(_searched, hasLength(1));
    await tester.tap(find.byKey(detailsSearchStripKey));
    await tester.pumpAndSettle();
    expect(find.text(DetailsSearchText.progress(0, 2)), findsOneWidget);
    await tester.tap(find.byKey(detailsSearchDoneKey));
    await pumpDetailsSearch(tester);
    expect(await _stored(), isEmpty);
    expect(find.byKey(detailsSearchStripKey), findsNothing);
  });

  testWidgets('without any answer it stops instead of going through all', (
    tester,
  ) async {
    final ids = await _seed(6);
    for (final id in ids) {
      fakeDetails.missingBy[id] = [_failed, _filled];
    }
    await searchWholeLibrary(tester);
    expect(_searched, ids.take(detailsSearchMaxFailures));
    expect(
      find.text(DetailsSearchText.stopped(DetailsSearchStop.noAnswer)),
      findsOneWidget,
    );
    for (final id in ids) {
      fakeDetails.missingBy[id] = [_filled];
    }
    await tester.tap(find.byKey(detailsSearchGoOnKey));
    await pumpDetailsSearch(tester);
    expect(_searched.skip(detailsSearchMaxFailures), ids);
    expect(find.text(DetailsSearchText.filled(6)), findsOneWidget);
  });

  testWidgets('books without an answer can be tried again', (tester) async {
    final ids = await _seed(2);
    fakeDetails.missingBy[ids[0]] = [_failed, _filled];
    await searchWholeLibrary(tester);
    expect(find.text(DetailsSearchText.failed(1)), findsOneWidget);
    await tester.tap(find.byKey(detailsSearchTryAgainKey));
    await pumpDetailsSearch(tester);
    expect(_searched, [ids[0], ids[1], ids[0]]);
    expect(find.text(DetailsSearchText.failed(1)), findsNothing);
  });

  testWidgets('what is stored holds no title', (tester) async {
    await _seed(2);
    await searchWholeLibrary(tester);
    final stored = await _stored();
    expect(stored.keys, {detailsSearchBooksKey, detailsSearchProgressKey});
    expect(stored.values.join(), isNot(contains('Book 1')));
    for (final e in stored.entries) {
      expect(isBackupSettingExcluded(e.key, e.value), isTrue);
    }
  });

  testWidgets('a choice from the result adds the other details too', (
    tester,
  ) async {
    final book = await testLibrary.addBook('dracula');
    fakeDetails.keptBy[book.id] = threeKeptCandidates('Open Library');
    fakeDetails.missingBy[book.id] = [
      const BookLookup(BookLookupOutcome.needsChoice),
    ];
    await searchWholeLibrary(tester);
    await tester.tap(find.byKey(detailsSearchBookKey(book.id)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(candidateKey('open-library/OL2')));
    await tester.pumpAndSettle();
    expect(fakeDetails.detailed, ['open-library/OL2']);
    expect(find.text(DetailsSearchText.choose(1)), findsNothing);
    expect(find.text(DetailsSearchText.filled(1)), findsOneWidget);
  });

  testWidgets('details that could not be stored are not passed over', (
    tester,
  ) async {
    fakeDetails.detailsWork = false;
    await seedKeptCandidates('dracula', 'Open Library');
    await openBookActions(tester, 'dracula');
    await tester.tap(find.text('Review details'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(candidateKey('open-library/OL2')));
    await tester.pumpAndSettle();
    expect(find.text(applyPartlyFailedText), findsOneWidget);
    expect(fakeDetails.applied, isEmpty);
  });

  testWidgets('a candidate says who reads it and how long it is', (
    tester,
  ) async {
    final book = await testLibrary.addBook('dracula');
    fakeDetails.keptBy[book.id] = const [
      DetailCandidate(
        pluginId: 'open-library',
        pluginName: 'Open Library',
        candidateId: 'x',
        title: 'Dracula',
        narrators: ['Alan Smith'],
        lengthSeconds: 5400,
      ),
    ];
    await openBookActions(tester, 'dracula');
    await tester.tap(find.text('Review details'));
    await tester.pumpAndSettle();
    expect(find.text('Narrated by Alan Smith · 1 h 30 min'), findsOneWidget);
  });

  for (final (name, mode, scale) in [
    ('light', 'light', 1.0),
    ('dark', 'dark', 1.0),
    ('text200', 'light', 2.0),
  ]) {
    testWidgets('the question and the result, $name', (tester) async {
      await setDeviceBrightness(tester, mode);
      useDevice(tester, phone, textScale: scale);
      final dune = await testLibrary.addBook('Dune');
      final emma = await testLibrary.addBook('Emma');
      final ulysses = await testLibrary.addBook('Ulysses');
      fakeDetails.sourcePlugins = [
        (id: 'example-club', name: 'Example Club'),
        (id: 'open-library', name: 'Open Library'),
      ];
      fakeDetails.missingBy.addAll({
        dune.id: [
          const BookLookup(
            BookLookupOutcome.filled,
            signInNeeded: {'example-club'},
          ),
        ],
        emma.id: [const BookLookup(BookLookupOutcome.needsChoice)],
        ulysses.id: [const BookLookup(BookLookupOutcome.nothingFound)],
      });
      await openLibrarySearch(tester);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/details_search_question_$name.png'),
      );
      await tester.tap(find.byKey(detailsSearchStartKey));
      await pumpDetailsSearch(tester);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/details_search_result_$name.png'),
      );
    }, tags: ['golden']);
  }
}
