import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/search/search_recents.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_connectivity_source.dart';
import '../../support/library_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';
import '../../support/shell_harness.dart';

void main() {
  Future<void> openWithStore(WidgetTester tester) async {
    pluginScenario.plugin('Mock Store');
    await openSearchTab(tester);
  }

  testWidgets('plugins are asked 2 s after the last key, with the full text', (
    tester,
  ) async {
    await openWithStore(tester);
    await tester.enterText(find.byKey(searchFieldKey), 'dra');
    searchScenario.clock.advance(const Duration(milliseconds: 1900));
    await settleSearch(tester);
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    await tester.pump();
    searchScenario.clock.advance(const Duration(milliseconds: 1900));
    await settleSearch(tester);
    expect(searchScenario.port.calls, isEmpty);
    searchScenario.clock.advance(const Duration(milliseconds: 100));
    await settleSearch(tester);
    expect(searchScenario.port.calls.map((c) => c.query), ['dracula']);
  });

  testWidgets('keeps the library first, sections grouped, notes counted', (
    tester,
  ) async {
    await testLibrary.addBook('Dracula', author: 'Bram Stoker');
    await openWithStore(tester);
    await typeQuery(tester, '  dracula ');
    final library = tester.getTopLeft(
      find.byKey(searchSectionHeaderKey('library')),
    );
    final store = tester.getTopLeft(
      find.byKey(searchSectionHeaderKey('mock-store')),
    );
    expect(library.dy, lessThan(store.dy));
    expect(find.text('Mock Store, 5 results'), findsOneWidget);
    expect(find.text('In your library, 1 result'), findsOneWidget);
    expect(searchScenario.port.calls.single.query, 'dracula');
  });

  testWidgets('a slow source shows its own loading state only', (tester) async {
    await testLibrary.addBook('Dracula');
    searchScenario.hold('mock-store');
    await openWithStore(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('Searching'), findsOneWidget);
    expect(find.text('In your library, 1 result'), findsOneWidget);
    searchScenario.release('mock-store', pageOf(20, 'mock-store'));
    await settleSearch(tester);
    expect(find.text('Searching'), findsNothing);
    expect(find.text('Mock Store, 20 results'), findsOneWidget);
  });

  testWidgets('a failed source offers Try again for that source only', (
    tester,
  ) async {
    pluginScenario.plugin('Mock Store');
    pluginScenario.plugin('Fast Store');
    var failures = 1;
    searchScenario.port.handlers['mock-store'] = (_) async => failures-- > 0
        ? const PluginSearchRefusal(SourceStatus.failed)
        : pageOf(3, 'mock-store');
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('Fast Store, 5 results'), findsOneWidget);
    await tester.drag(find.bySubtype<ListView>().first, const Offset(0, -200));
    await tester.pump();
    expect(find.text('Mock Store could not be searched'), findsOneWidget);
    // The rows above the retry control are taller now (cover and badge).
    await tester.ensureVisible(find.byKey(searchRetryKey('mock-store')));
    await tester.pump();
    await tester.tap(find.byKey(searchRetryKey('mock-store')));
    await settleSearch(tester);
    final retried = searchScenario.port.calls
        .where((c) => c.pluginId == 'fast-store')
        .length;
    expect(retried, 1);
    expect(find.text('Mock Store, 3 results'), findsOneWidget);
  });

  testWidgets('a rate limited source re-enables Try again after the wait', (
    tester,
  ) async {
    pluginScenario.plugin('Mock Store');
    searchScenario.port.handlers['mock-store'] = (_) async =>
        const PluginSearchRefusal(
          SourceStatus.rateLimited,
          retryAfterSeconds: 60,
        );
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('Try again in a minute'), findsOneWidget);
    FilledButton retry() =>
        tester.widget<FilledButton>(find.byKey(searchRetryKey('mock-store')));
    expect(retry().onPressed, isNull);
    searchScenario.clock.advance(const Duration(seconds: 59));
    await tester.pump();
    expect(retry().onPressed, isNull);
    searchScenario.clock.advance(const Duration(seconds: 1));
    await tester.pump();
    expect(retry().onPressed, isNotNull);
  });

  testWidgets('a source that needs an account says so', (tester) async {
    pluginScenario.plugin('Mock Store');
    searchScenario.port.handlers['mock-store'] = (_) async =>
        const PluginSearchRefusal(SourceStatus.needsSignIn);
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('Sign in to search Mock Store'), findsOneWidget);
  });

  testWidgets('offline shows the banner, library only, and resumes online', (
    tester,
  ) async {
    searchScenario.connectivity.isOnline = false;
    await testLibrary.addBook('Dracula');
    await openWithStore(tester);
    await typeQuery(tester, 'dracula');
    expect(find.byKey(searchOfflineBannerKey), findsOneWidget);
    expect(
      find.text('You are offline. Showing your library only.'),
      findsOneWidget,
    );
    expect(find.text('Offline'), findsOneWidget);
    expect(searchScenario.port.calls, isEmpty);
    searchScenario.connectivity.isOnline = true;
    await settleSearch(tester);
    expect(find.byKey(searchOfflineBannerKey), findsNothing);
    expect(searchScenario.port.calls.single.query, 'dracula');
    expect(find.text('Mock Store, 5 results'), findsOneWidget);
  });

  testWidgets('the platform reporting no network shows the offline banner, '
      'and the query re-runs when it returns', (tester) async {
    final source = FakeConnectivitySource([ConnectivityResult.none]);
    final platform = PlatformConnectivity(
      source: source,
      clock: searchScenario.clock,
      debounce: Duration.zero,
    );
    addTearDown(platform.dispose);
    await platform.start();
    pluginScenario.plugin('Mock Store');
    await pumpGolpoApp(
      tester,
      location: AppRoutes.search,
      overrides: searchScenario.overrides(connectivityOverride: platform),
    );
    await typeQuery(tester, 'dracula');
    expect(find.byKey(searchOfflineBannerKey), findsOneWidget);
    expect(searchScenario.port.calls, isEmpty);

    source.set([ConnectivityResult.wifi]);
    searchScenario.clock.advance(Duration.zero);
    await settleSearch(tester);
    expect(find.byKey(searchOfflineBannerKey), findsNothing);
    expect(searchScenario.port.calls.single.query, 'dracula');
  });

  testWidgets('Show more appends the next page with the same token', (
    tester,
  ) async {
    pluginScenario.plugin('Mock Store');
    searchScenario.port.handlers['mock-store'] = (call) async =>
        call.page == null
        ? pageOf(2, 'mock-store', nextPage: 'p2')
        : pageOf(2, 'mock-store', start: 2);
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    await tester.ensureVisible(find.byKey(searchFooterActionKey('mock-store')));
    await tester.tap(find.byKey(searchFooterActionKey('mock-store')));
    await settleSearch(tester);
    expect(searchScenario.port.calls.last.page, 'p2');
    expect(find.text('Mock Store, 4 results'), findsOneWidget);
    expect(find.byKey(searchFooterActionKey('mock-store')), findsNothing);
  });

  testWidgets('a failed page keeps the items and offers Try again', (
    tester,
  ) async {
    pluginScenario.plugin('Mock Store');
    var fail = true;
    searchScenario.port.handlers['mock-store'] = (call) async {
      if (call.page == null) return pageOf(2, 'mock-store', nextPage: 'p2');
      return fail
          ? const PluginSearchRefusal(SourceStatus.failed)
          : pageOf(1, 'mock-store', start: 2);
    };
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    await tester.tap(find.byKey(searchFooterActionKey('mock-store')));
    await settleSearch(tester);
    expect(find.text('Could not load more'), findsOneWidget);
    expect(find.text('Mock Store, 2 results'), findsOneWidget);
    fail = false;
    await tester.tap(find.byKey(searchFooterActionKey('mock-store')));
    await settleSearch(tester);
    expect(find.text('Mock Store, 3 results'), findsOneWidget);
  });

  testWidgets('plugin text is drawn as plain text', (tester) async {
    pluginScenario.plugin('Mock Store');
    searchScenario.port.handlers['mock-store'] = (_) async =>
        const PluginSearchPageAnswer(
          PluginSearchPage(
            items: [
              PluginBookItem(
                id: 'x',
                title: '<b>Free</b> https://evil.example',
                authors: ['A'],
                availability: FreeAvailability(),
              ),
            ],
          ),
        );
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('<b>Free</b> https://evil.example'), findsOneWidget);
  });

  testWidgets('the clear control empties the field and cancels the search', (
    tester,
  ) async {
    searchScenario.hold('mock-store');
    await openWithStore(tester);
    await typeQuery(tester, 'dracula');
    await tester.tap(find.byKey(searchClearKey));
    await settleSearch(tester);
    expect(searchFieldText(tester), isEmpty);
    expect(searchScenario.port.calls.single.cancel.isCancelled, isTrue);
    expect(find.byKey(searchSectionHeaderKey('mock-store')), findsNothing);
  });

  testWidgets('no results anywhere explains what to do', (tester) async {
    searchScenario.port.handlers['mock-store'] = (_) async =>
        const PluginSearchPageAnswer(PluginSearchPage(items: []));
    await openWithStore(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('No results for dracula'), findsOneWidget);
    expect(find.text('Check the spelling'), findsOneWidget);
    expect(find.text('Add a plugin'), findsOneWidget);
  });

  testWidgets('without a search plugin only the library is searched', (
    tester,
  ) async {
    await testLibrary.addBook('Dracula');
    await openSearchTab(tester);
    await typeQuery(tester, 'dracula');
    expect(find.text('Dracula'), findsOneWidget);
    await tester.tap(find.byKey(searchAddPluginNoteKey));
    await tester.pumpAndSettle();
    expect(find.byType(PluginListScreen), findsOneWidget);
  });

  testWidgets('recent searches rerun at once, remove and clear', (
    tester,
  ) async {
    await openWithStore(tester);
    await typeQuery(tester, 'dracula');
    await submitQuery(tester);
    await tester.tap(find.byKey(searchClearKey));
    await settleSearch(tester);
    expect(find.byKey(recentSearchKey('dracula')), findsOneWidget);
    // Another query, then back to the list: newest first.
    await tester.enterText(find.byKey(searchFieldKey), 'carmilla');
    await submitQuery(tester);
    await tester.tap(find.byKey(searchClearKey));
    await settleSearch(tester);
    expect(
      tester.getTopLeft(find.byKey(recentSearchKey('carmilla'))).dy,
      lessThan(tester.getTopLeft(find.byKey(recentSearchKey('dracula'))).dy),
    );
    // A recent search does not wait (its answers here are forgotten).
    searchScenario.port.calls.clear();
    searchScenario.clock.advance(searchMemoryAge);
    await tester.tap(find.byKey(recentSearchKey('dracula')));
    await settleSearch(tester);
    expect(searchFieldText(tester), 'dracula');
    expect(searchScenario.port.calls.single.query, 'dracula');
    await tester.tap(find.byKey(searchClearKey));
    await settleSearch(tester);
    await tester.tap(find.byKey(recentRemoveKey('carmilla')));
    await settleSearch(tester);
    expect(find.byKey(recentSearchKey('carmilla')), findsNothing);
    await tester.tap(find.byKey(recentClearAllKey));
    await settleSearch(tester);
    await tester.tap(find.text('Clear all').last);
    await settleSearch(tester);
    expect(find.byKey(recentSearchKey('dracula')), findsNothing);
    expect(find.text('Search for audiobooks'), findsOneWidget);
  });
}
