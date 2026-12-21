import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../../support/library_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_harness.dart';

void main() {
  testWidgets('a chip narrows the view; every source was still queried', (
    tester,
  ) async {
    await showLibraryAndPluginResults(tester, 'Mock Store');
    expect(searchScenario.port.calls, hasLength(1));
    await tapChip(tester, 'In your library');
    expect(find.byKey(searchSectionHeaderKey('mock-store')), findsNothing);
    expect(find.byKey(searchSectionHeaderKey('library')), findsOneWidget);
    // Back to All: the other section is there again, no new query.
    await tapChip(tester, 'All');
    expect(find.byKey(searchSectionHeaderKey('mock-store')), findsOneWidget);
    expect(searchScenario.port.calls, hasLength(1));
  });

  testWidgets('selection resets when the query changes', (tester) async {
    await showLibraryAndPluginResults(tester, 'Mock Store');
    await tapChip(tester, 'Mock Store');
    expect(chipIsSelected(tester, 'Mock Store'), isTrue);
    await typeQuery(tester, 'stoker');
    expect(chipIsSelected(tester, 'All'), isTrue);
  });

  testWidgets('an excluded plugin is not called by the next query', (
    tester,
  ) async {
    await testLibrary.addBook('Dracula');
    addSearchPlugin('Mock Store');
    await openSearchTab(tester);
    await openSourcesSheet(tester);
    await tester.tap(
      find.byKey(searchSourceToggleKey(pluginScenario.plugin('Mock Store').id)),
    );
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await typeQuery(tester, 'dracula');
    expect(searchScenario.port.calls, isEmpty);
    expect(find.byKey(searchChipKey('mock-store')), findsNothing);
  });

  group('sign-in', () {
    Future<void> open(WidgetTester tester) async {
      addSearchPlugin('Mock Store');
      searchScenario.port.handlers['mock-store'] = (_) async =>
          const PluginSearchRefusal(SourceStatus.needsSignIn);
      await openSearchTab(tester);
      await typeQuery(tester, 'dracula');
    }

    testWidgets('success asks the section again', (tester) async {
      await open(tester);
      searchScenario.launcher.onSignIn = () {
        pluginScenario.plugin('Mock Store').account =
            const PluginAccountSnapshot(state: PluginAccountState.signedIn);
        searchScenario.port.handlers['mock-store'] = (_) async =>
            pageOf(2, 'mock-store');
      };
      await tester.tap(find.byKey(searchSignInKey('mock-store')));
      await settleSearch(tester);
      expect(find.text('Mock Store, 2 results'), findsOneWidget);
    });

    testWidgets('cancel leaves the section as it was', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(searchSignInKey('mock-store')));
      await settleSearch(tester);
      expect(searchScenario.launcher.signIns, ['mock-store']);
      expect(searchScenario.port.callsFor('dracula'), hasLength(1));
      expect(find.text('Sign in to search Mock Store'), findsOneWidget);
    });
  });
}
