// Accessibility pass for the Search tab (task 1.13 of
// add-search-and-downloads; openspec config: screen reader labels, 44 pt
// targets, text scaling). Every state is opened on a 320 pt wide phone at 200%
// text in the dark and the light theme and checked for: a label on every tap
// target, targets of at least 44 by 44 pt, text contrast, no overflow and no
// live region that would repeat on rebuild. Each state also has a golden.
// Regenerate them from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/search/a11y_test.dart

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/search_harness.dart';
import '../../theme/font_loader.dart';

const _themes = [('dark', true), ('light', false)];

/// Runs every check on what is on screen, then compares the golden.
Future<void> _audit(
  WidgetTester tester,
  String name,
  bool dark, {
  bool golden = true,
}) async {
  final handle = tester.ensureSemantics();
  try {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '$name overflows');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // The project's rule is 44 by 44 pt (not Android's 48 dp).
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
      expect(
        node.getSemanticsData().flagsCollection.isLiveRegion,
        isFalse,
        reason: 'announcements are sent once, not through live regions',
      );
    }
    if (golden) {
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile(
          'goldens/a11y_${name}_${dark ? 'dark' : 'light'}.png',
        ),
      );
    }
  } finally {
    handle.dispose();
  }
}

Future<void> _open(
  WidgetTester tester, {
  required bool dark,
  double height = 640,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  useNarrowPhone(tester, height: height);
  await openSearchTab(tester);
}

/// A result with everything a row can carry.
const _longTitle =
    'The Complete Annotated Collected Works of an Extraordinarily Prolific '
    'Author, Volume One';

void main() {
  setUpAll(loadGolpoFonts);

  for (final (theme, dark) in _themes) {
    group('search tab at 200% text on 320 pt, $theme theme', () {
      testWidgets('recent searches', tags: ['golden'], (tester) async {
        pluginScenario.plugin('Mock Store');
        for (final q in [
          'dracula',
          'a very long recent search about vampires',
        ]) {
          await seedRecent(q);
        }
        await _open(tester, dark: dark);
        await _audit(tester, 'recent', dark);
      });

      testWidgets('no recent searches, no plugin', tags: ['golden'], (
        tester,
      ) async {
        pluginScenario.plugins.clear();
        await _open(tester, dark: dark);
        await _audit(tester, 'initial_no_plugin', dark);
      });

      testWidgets('no recent searches', tags: ['golden'], (tester) async {
        pluginScenario.plugin('Mock Store');
        await _open(tester, dark: dark);
        await _audit(tester, 'initial', dark);
      });

      testWidgets('results with chips and show more', tags: ['golden'], (
        tester,
      ) async {
        await testLibrary.addBook(
          'Dracula',
          author: 'Bram Stoker',
          percent: 40,
        );
        pluginScenario.plugin('Mock Store');
        searchScenario.port.handlers['mock-store'] = (_) async =>
            const PluginSearchPageAnswer(
              PluginSearchPage(
                items: [
                  PluginBookItem(
                    id: 'long',
                    title: _longTitle,
                    authors: ['Bram Stoker', 'Another Author'],
                    narrators: ['Alan Smith'],
                    durationSeconds: 41400,
                    availability: CreditAvailability(1),
                    // The widest tags the contract lets through.
                    tags: ['M4B', 'WWWWWWWWWWWWWWWW', 'Full cast'],
                  ),
                  PluginBookItem(
                    id: 'plain',
                    title: 'Dracula',
                    authors: [],
                    availability: FreeAvailability(),
                  ),
                ],
                nextPage: 'page-2',
              ),
            );
        await _open(tester, dark: dark);
        await typeQuery(tester, 'dracula');
        await _audit(tester, 'results', dark);
        await tester.drag(
          find.bySubtype<ListView>().first,
          const Offset(0, -2000),
        );
        await _audit(tester, 'results_end', dark);
      });

      testWidgets('plugins wait', tags: ['golden'], (tester) async {
        await testLibrary.addBook('Dracula', author: 'Bram Stoker');
        pluginScenario.plugin('Mock Store');
        pluginScenario.plugin('Fast Store');
        await _open(tester, dark: dark, height: 800);
        await tester.enterText(find.byKey(searchFieldKey), 'dracula');
        await tester.pump();
        searchScenario.clock.advance(const Duration(seconds: 1));
        await _audit(tester, 'plugins_wait', dark);
        // Two letters: the line says why nothing happens by itself.
        await tester.enterText(find.byKey(searchFieldKey), 'dr');
        await tester.pump();
        searchScenario.clock.advance(libraryQueryDelay);
        await settleSearch(tester);
        searchScenario.clock.advance(const Duration(minutes: 1));
        await _audit(tester, 'plugins_wait_short', dark);
        // The filter shows the line under the name of the plugin.
        await tapChip(tester, 'Mock Store');
        await _audit(tester, 'plugins_wait_filter', dark, golden: false);
        expect(find.byKey(searchNowKey), findsOneWidget);
        expect(searchScenario.port.calls, isEmpty);
      });

      testWidgets('problem states', tags: ['golden'], (tester) async {
        for (final n in ['Mock Store', 'Fast Store', 'Pay Store']) {
          pluginScenario.plugin(n);
        }
        searchScenario.port.handlers['mock-store'] = (_) async =>
            const PluginSearchRefusal(SourceStatus.failed);
        searchScenario.port.handlers['fast-store'] = (_) async =>
            const PluginSearchRefusal(
              SourceStatus.rateLimited,
              retryAfterSeconds: 60,
            );
        searchScenario.port.handlers['pay-store'] = (_) async =>
            const PluginSearchRefusal(SourceStatus.needsSignIn);
        await _open(tester, dark: dark, height: 1100);
        await typeQuery(tester, 'dracula');
        await _audit(tester, 'problems', dark);
      });

      testWidgets('offline', tags: ['golden'], (tester) async {
        searchScenario.connectivity.isOnline = false;
        await testLibrary.addBook('Dracula', author: 'Bram Stoker');
        pluginScenario.plugin('Mock Store');
        await _open(tester, dark: dark);
        await typeQuery(tester, 'dracula');
        await _audit(tester, 'offline', dark);
      });

      testWidgets('no results', tags: ['golden'], (tester) async {
        pluginScenario.plugin('Mock Store');
        searchScenario.port.handlers['mock-store'] = (_) async =>
            const PluginSearchPageAnswer(PluginSearchPage(items: []));
        await _open(tester, dark: dark);
        await typeQuery(tester, 'zzzz');
        await _audit(tester, 'no_results', dark);
      });

      // The text section is audited like the others but has no golden file of
      // its own: the row is the same widget as an audiobook row.
      testWidgets('text section, chips and sources sheet', (tester) async {
        addTextsPlugin('Project Gutenberg');
        pluginScenario.plugin('Project Gutenberg').network = [
          'catalogue.example.org',
        ];
        searchScenario.textPort.handlers['project-gutenberg'] = (_) async =>
            textPageOf([
              textItem('long', title: _longTitle, authors: ['A', 'B']),
              textItem('plain', authors: []),
            ], nextPage: 'p2');
        await _open(tester, dark: dark);
        await typeQuery(tester, 'dracula');
        await _audit(tester, 'text', dark, golden: false);
        await tester.drag(
          find.bySubtype<ListView>().first,
          const Offset(0, -2000),
        );
        await _audit(tester, 'text_end', dark, golden: false);
        await openSourcesSheet(tester);
        await _audit(tester, 'text_sources', dark, golden: false);
      });

      testWidgets('sources sheet', tags: ['golden'], (tester) async {
        pluginScenario.plugin('Mock Store');
        pluginScenario.plugin('A Rather Long Store Name Indeed');
        await _open(tester, dark: dark);
        await openSourcesSheet(tester);
        await _audit(tester, 'sources', dark);
      });
    });
  }

  group('announcements', () {
    testWidgets('each is polite, once, and focus stays in the field', (
      tester,
    ) async {
      recordAnnouncements(tester);
      pluginScenario.plugin('Mock Store');
      searchScenario.hold('mock-store');
      await openSearchTab(tester);
      await tester.tap(find.byKey(searchFieldKey));
      await typeQuery(tester, 'dracula');
      final focus = FocusManager.instance.primaryFocus;
      expect(searchA11y.said, isEmpty, reason: 'the library is not announced');
      searchScenario.release('mock-store', pageOf(20, 'mock-store'));
      await settleSearch(tester);
      expect(searchA11y.said, [('Mock Store, 20 results', true)]);
      // Rebuilds (rotation, scrolling back, a repeated state) say nothing.
      useNarrowPhone(tester);
      await tester.pumpAndSettle();
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, -3000),
      );
      await tester.drag(
        find.bySubtype<ListView>().first,
        const Offset(0, 3000),
      );
      await tester.pumpAndSettle();
      expect(searchA11y.said, hasLength(1));
      expect(FocusManager.instance.primaryFocus, same(focus));
    });

    testWidgets('a failed section, offline and a lifted rate limit', (
      tester,
    ) async {
      recordAnnouncements(tester);
      pluginScenario.plugin('Mock Store');
      pluginScenario.plugin('Fast Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          const PluginSearchRefusal(SourceStatus.failed);
      searchScenario.port.handlers['fast-store'] = (_) async =>
          const PluginSearchRefusal(
            SourceStatus.rateLimited,
            retryAfterSeconds: 30,
          );
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(searchA11y.said.map((s) => s.$1), [
        'Fast Store: Try again in 30 seconds',
        'Mock Store could not be searched',
      ]);
      searchScenario.clock.advance(const Duration(seconds: 30));
      await tester.pump();
      expect(searchA11y.said.last.$1, 'You can try Fast Store again');
      expect(searchA11y.said.every((s) => s.$2), isTrue);
    });

    testWidgets('offline is announced once per query', (tester) async {
      recordAnnouncements(tester);
      searchScenario.connectivity.isOnline = false;
      pluginScenario.plugin('Mock Store');
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(
        searchA11y.said.where((s) => s.$1.startsWith('You are offline')),
        hasLength(1),
      );
    });

    testWidgets('a sign-in prompt is not announced', (tester) async {
      recordAnnouncements(tester);
      pluginScenario.plugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          const PluginSearchRefusal(SourceStatus.needsSignIn);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(searchA11y.said, isEmpty);
    });
  });

  group('text announcements', () {
    testWidgets('a text section is announced once, politely', (tester) async {
      recordAnnouncements(tester);
      await showTextItems(tester, [textItem('g345')]);
      expect(searchA11y.said, [('Project Gutenberg, 1 result', true)]);
      useNarrowPhone(tester);
      await tester.pumpAndSettle();
      expect(searchA11y.said, hasLength(1));
    });
  });

  group('semantics', () {
    testWidgets('a row reads narrator and length after the core label', (
      tester,
    ) async {
      await showSearchItem(
        tester,
        title: 'Dracula',
        narrators: const ['Alan Smith'],
        durationSeconds: 41400,
      );
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(shownSearchRow).label,
        'Dracula, Bram Stoker, Mock Store, Narrated by Alan Smith, '
        '11 hours 30 minutes',
      );
      handle.dispose();
    });

    testWidgets('a section header is one heading with name and count', (
      tester,
    ) async {
      await showLibraryAndPluginResults(tester, 'Mock Store');
      final handle = tester.ensureSemantics();
      expect(headingLabels(tester), [
        'Search',
        'In your library, 1 result',
        'Mock Store, 5 results',
      ]);
      handle.dispose();
    });

    testWidgets('a text row and its section header read in full', (
      tester,
    ) async {
      await showTextItems(tester, [textItem('g345')]);
      final handle = tester.ensureSemantics();
      expect(headingLabels(tester), [
        'Search',
        'In your library',
        'Project Gutenberg, 1 result',
      ]);
      expect(
        tester.getSemantics(shownSearchRow).label,
        'Dracula, Bram Stoker, Project Gutenberg, free text, EPUB and TXT',
      );
      handle.dispose();
    });

    testWidgets('chips say selected and problem', (tester) async {
      pluginScenario.plugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          const PluginSearchRefusal(SourceStatus.failed);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      final handle = tester.ensureSemantics();
      final problem = tester.getSemantics(
        find.byKey(searchChipKey('mock-store')),
      );
      expect(problem.label, 'Mock Store, problem');
      expect(isSelectedNode(problem), isFalse);
      await tapChip(tester, 'Mock Store');
      expect(
        isSelectedNode(
          tester.getSemantics(find.byKey(searchChipKey('mock-store'))),
        ),
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('show more can be activated by a screen reader', (
      tester,
    ) async {
      pluginScenario.plugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          pageOf(3, 'mock-store', nextPage: 'p2');
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      final handle = tester.ensureSemantics();
      final node = tester.getSemantics(
        find.byKey(searchFooterActionKey('mock-store')),
      );
      expect(node.label, 'Show more results from Mock Store');
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    testWidgets('the chip row scrolls and clips nothing at 320 pt', (
      tester,
    ) async {
      for (final n in ['Mock Store', 'Fast Store', 'A Long Named Store']) {
        pluginScenario.plugin(n);
      }
      useNarrowPhone(tester);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(tester.takeException(), isNull);
      final row = tester.getRect(find.byKey(searchChipRowKey));
      for (final chip in chipFinders()) {
        await tester.ensureVisible(chip);
        await tester.pump();
        final r = tester.getRect(chip);
        expect(r.left, greaterThanOrEqualTo(row.left - 0.5));
        expect(r.right, lessThanOrEqualTo(row.right + 0.5));
        expect(r.height, greaterThanOrEqualTo(44));
      }
    });
  });
}

/// Puts [query] into the recent searches before the app opens.
Future<void> seedRecent(String query) async {
  await testLibrary.ready;
  final db = testLibrary.db;
  await DriftSearchHistoryStore(
    db,
    settings: DriftSettingsStore(db),
    clock: searchScenario.clock,
  ).record(query);
}
