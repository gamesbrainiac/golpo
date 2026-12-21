// Task 1.15 of add-search-and-downloads: the text section of the Search tab,
// over a FAKE texts source (no plugin host, no network).
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';

const _gutenberg = 'Project Gutenberg';

String get _gutenbergId => pluginScenario.plugin(_gutenberg).id;

void main() {
  testWidgets('a texts plugin is queried by default, below the audiobooks', (
    tester,
  ) async {
    await testLibrary.addBook('Dracula', author: 'Bram Stoker');
    addSearchPlugin('Mock Store');
    addTextsPlugin(_gutenberg);
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(searchScenario.textPort.calls.map((c) => c.query), ['dracula']);
    expect(searchScenario.textPort.calls.single.pluginId, _gutenbergId);
    // The chips follow the order of the sections.
    double chipX(String id) =>
        tester.getTopLeft(find.byKey(searchChipKey(id))).dx;
    expect(chipX('mock-store'), greaterThan(chipX('library')));
    expect(chipX(_gutenbergId), greaterThan(chipX('mock-store')));
    await tester.scrollUntilVisible(
      find.byKey(searchSectionHeaderKey(_gutenbergId)),
      300,
      scrollable: find.descendant(
        of: find.byType(SearchResultsList),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Project Gutenberg, 1 result'), findsOneWidget);
  });

  testWidgets('a text row has the Free text badge and its formats', (
    tester,
  ) async {
    await showTextItems(tester, [
      textItem('g345', formats: [TextFormat.epub, TextFormat.txt]),
    ]);
    final row = find.byKey(searchResultKey(_gutenbergId, 'g345'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(
        of: row,
        matching: find.byKey(searchResultBadgeKey(_gutenbergId, 'g345')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Free text')),
      findsOne,
    );
    expect(
      find.descendant(of: row, matching: find.text('EPUB and TXT')),
      findsOne,
    );
    expect(
      find.descendant(
        of: row,
        matching: find.text('Bram Stoker · Project Gutenberg'),
      ),
      findsOneWidget,
    );
    // A text has no price, narrator or length.
    expect(find.textContaining('Narrated'), findsNothing);
    expect(find.textContaining(RegExp(r'[\$€£¥]')), findsNothing);
  });

  testWidgets('a row is read as title, author, source, free text, formats', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await showTextItems(tester, [textItem('g345')]);
    expect(
      tester.getSemantics(shownSearchRow).label,
      'Dracula, Bram Stoker, Project Gutenberg, free text, EPUB and TXT',
    );
    handle.dispose();
  });

  testWidgets('text is plain text: markup is literal', (tester) async {
    await showTextItems(tester, [
      textItem('m', title: '<b>Bold</b> https://evil.example'),
    ]);
    expect(find.text('<b>Bold</b> https://evil.example'), findsOneWidget);
  });

  testWidgets('choosing a text result opens the text hook, not the book', (
    tester,
  ) async {
    await showTextItems(tester, [textItem('g345')]);
    await tester.tap(shownSearchRow);
    await settleSearch(tester);
    expect(searchScenario.openedTexts.map((r) => r.itemId), ['g345']);
    expect(searchScenario.opened, isEmpty);
  });

  group('sections', () {
    testWidgets('has a chip, narrowing to its section', (tester) async {
      await testLibrary.addBook('Dracula');
      addTextsPlugin(_gutenberg);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(find.byKey(searchChipKey(_gutenbergId)), findsOneWidget);
      await tapChip(tester, _gutenberg);
      expect(find.byKey(searchSectionHeaderKey('library')), findsNothing);
      expect(find.byKey(searchSectionHeaderKey(_gutenbergId)), findsOneWidget);
      expect(searchScenario.textPort.calls, hasLength(1));
    });

    testWidgets('shows more with the plugin token', (tester) async {
      addTextsPlugin(_gutenberg);
      searchScenario.textPort.handlers[_gutenbergId] = (call) async =>
          call.page == null
          ? textPageOf([textItem('a')], nextPage: 'p2')
          : textPageOf([textItem('b', title: 'Carmilla')]);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      await tester.tap(find.byKey(searchFooterActionKey(_gutenbergId)));
      await settleSearch(tester);
      expect(searchScenario.textPort.calls.map((c) => c.page), [null, 'p2']);
      expect(find.text('Carmilla'), findsOneWidget);
      expect(find.byKey(searchFooterActionKey(_gutenbergId)), findsNothing);
    });

    testWidgets('an error shows only in its section, with Try again', (
      tester,
    ) async {
      await testLibrary.addBook('Dracula');
      addTextsPlugin(_gutenberg);
      searchScenario.textPort.handlers[_gutenbergId] = (_) async =>
          const TextSearchRefusal(SourceStatus.failed);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(find.text('Project Gutenberg could not be searched'), findsOne);
      expect(find.byKey(searchRetryKey(_gutenbergId)), findsOneWidget);
      expect(find.text('Dracula'), findsOneWidget, reason: 'the library row');
    });

    testWidgets('a rate limit shows the wait', (tester) async {
      addTextsPlugin(_gutenberg);
      searchScenario.textPort.handlers[_gutenbergId] = (_) async =>
          const TextSearchRefusal(
            SourceStatus.rateLimited,
            retryAfterSeconds: 30,
          );
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(find.text('Try again in 30 seconds'), findsOneWidget);
    });

    testWidgets('offline: not called, shown as offline', (tester) async {
      searchScenario.connectivity.isOnline = false;
      await testLibrary.addBook('Dracula');
      addTextsPlugin(_gutenberg);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(searchScenario.textPort.calls, isEmpty);
      expect(find.text('Offline'), findsOneWidget);
    });

    testWidgets('a disabled texts plugin is not queried', (tester) async {
      addTextsPlugin(_gutenberg);
      pluginScenario.plugin(_gutenberg).state = const PluginDisabledByUser();
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
      expect(searchScenario.textPort.calls, isEmpty);
      expect(find.byKey(searchChipKey(_gutenbergId)), findsNothing);
    });
  });

  group('sources sheet', () {
    testWidgets('lists the texts plugin with domains, switch and the note', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      addTextsPlugin(_gutenberg);
      pluginScenario.plugin(_gutenberg).network = ['catalogue.example.org'];
      await openSearchTab(tester);
      await openSourcesSheet(tester);
      expect(find.byKey(searchPrivacyNoteKey), findsOneWidget);
      expect(
        find.text(
          'Your query text is sent to the domains each included plugin '
          'declares.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(searchSourceTextsKey(_gutenbergId)), findsOneWidget);
      expect(find.text('catalogue.example.org'), findsOneWidget);
      final toggle = find.byKey(searchSourceToggleKey(_gutenbergId));
      expect(tester.widget<Switch>(toggle).value, isTrue, reason: 'default on');
      expect(
        tester.getSemantics(toggle),
        matchesSemantics(
          label: 'Include Project Gutenberg in search',
          hasToggledState: true,
          isToggled: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      expect(tester.getSize(toggle).height, greaterThanOrEqualTo(44));
      handle.dispose();
    });

    testWidgets('switching it off: not queried, no section, no chip', (
      tester,
    ) async {
      await testLibrary.addBook('Dracula');
      addTextsPlugin(_gutenberg);
      await openSearchTab(tester);
      await openSourcesSheet(tester);
      await tester.tap(find.byKey(searchSourceToggleKey(_gutenbergId)));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await typeQuery(tester, 'dracula');
      expect(searchScenario.textPort.calls, isEmpty);
      expect(find.byKey(searchSectionHeaderKey(_gutenbergId)), findsNothing);
      expect(find.byKey(searchChipKey(_gutenbergId)), findsNothing);
    });

    testWidgets('a plugin with both capabilities: one entry, two sections', (
      tester,
    ) async {
      addTextsPlugin('Both Store', alsoSearches: true);
      final id = pluginScenario.plugin('Both Store').id;
      await openSearchTab(tester);
      await openSourcesSheet(tester);
      expect(find.byKey(searchSourceToggleKey(id)), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await typeQuery(tester, 'dracula');
      expect(searchScenario.port.calls.map((c) => c.pluginId), [id]);
      expect(searchScenario.textPort.calls.map((c) => c.pluginId), [id]);
      final textId = SearchSource.textSourceIdOf(id);
      expect(find.byKey(searchSectionHeaderKey(id)), findsOneWidget);
      expect(find.byKey(searchSectionHeaderKey(textId)), findsOneWidget);
      expect(find.text('Both Store texts, 1 result'), findsOneWidget);
      // The one switch governs both sections.
      await tester.tap(find.byKey(searchSourcesButtonKey));
      await settleSearch(tester);
      await tester.tap(find.byKey(searchSourceToggleKey(id)));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await typeQuery(tester, 'stoker');
      expect(searchScenario.port.callsFor('stoker'), isEmpty);
      expect(
        searchScenario.textPort.calls.where((c) => c.query == 'stoker'),
        isEmpty,
      );
    });
  });
}
