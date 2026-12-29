// How often the app asks plugins while searching (SRD-422), counted at the
// plugin port with the real controller, coordinator and memory: what the
// Search tab and the Link a text screen ask, and what makes the app forget.
@Timeout(Duration(seconds: 30))
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/companion_text/link/link_text_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_settings.dart';
import 'package:golpo/features/search/search_recents.dart';
import 'package:golpo/features/search/search_refresh.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/library_harness.dart';
import '../../support/link_text_harness.dart';
import '../../support/plugin_ui_harness.dart';
import '../../support/search_a11y_harness.dart';
import '../../support/search_harness.dart';

int _asked(String query, {String id = 'mock-store'}) =>
    searchScenario.port.callsFor(query).where((c) => c.pluginId == id).length;

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

Future<void> _submit(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(searchFieldKey), text);
  await submitQuery(tester);
}

/// Presses Search again for the text in the field.
Future<void> _submitAgain(WidgetTester tester) async {
  await tester.tap(find.byKey(searchFieldKey));
  await tester.pump();
  await submitQuery(tester);
}

Future<void> _wait(WidgetTester tester, Duration time) async {
  searchScenario.clock.advance(time);
  await settleSearch(tester);
}

void main() {
  Future<void> open(WidgetTester tester) async {
    pluginScenario.plugin('Mock Store');
    await openSearchTab(tester);
  }

  testWidgets('the page is never empty while the library waits', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Search for audiobooks'), findsOneWidget);
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    await tester.pump();
    expect(find.text('Search for audiobooks'), findsOneWidget);
    await _wait(tester, libraryQueryDelay);
    expect(find.text('Search for audiobooks'), findsNothing);
    expect(find.byKey(searchWaitingLineKey), findsOneWidget);
    expect(find.text('Searching'), findsNothing);
  });

  testWidgets('Search now asks once, and so does the keyboard after it', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byKey(searchFieldKey), 'It');
    await _wait(tester, const Duration(minutes: 1));
    expect(searchScenario.port.calls, isEmpty);
    await tester.tap(find.byKey(searchNowKey));
    await settleSearch(tester);
    expect(_asked('It'), 1);
    await _submitAgain(tester);
    await _wait(tester, const Duration(minutes: 1));
    expect(_asked('It'), 1);
    // It counts as a search the user ran.
    await tester.tap(find.byKey(searchClearKey));
    await settleSearch(tester);
    expect(find.byKey(recentSearchKey('It')), findsOneWidget);
  });

  testWidgets('one line stands for several plugins, and none is announced '
      'twice', (tester) async {
    recordAnnouncements(tester);
    pluginScenario.plugin('Fast Store');
    await open(tester);
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    await _wait(tester, const Duration(seconds: 1));
    expect(find.byKey(searchWaitingLineKey), findsOneWidget);
    expect(find.byKey(searchSectionHeaderKey('mock-store')), findsNothing);
    expect(searchA11y.said, isEmpty);
    await _wait(tester, const Duration(seconds: 1));
    expect(find.byKey(searchWaitingLineKey), findsNothing);
    final said = [
      ('Fast Store, 5 results', true),
      ('Mock Store, 5 results', true),
    ];
    expect(searchA11y.said, unorderedEquals(said));
    await _submitAgain(tester);
    expect(searchA11y.said, hasLength(2));
    // Fresh results are news.
    await tester.tap(find.byKey(searchRefreshKey));
    await settleSearch(tester);
    expect(searchA11y.said, unorderedEquals([...said, ...said]));
  });

  testWidgets('going back to an earlier search shows it without asking', (
    tester,
  ) async {
    await open(tester);
    await _submit(tester, 'dracula');
    await _submit(tester, 'emma');
    await tester.enterText(find.byKey(searchFieldKey), 'dracula');
    await _wait(tester, libraryQueryDelay);
    expect(find.text('Mock Store, 5 results'), findsOneWidget);
    expect(find.byKey(searchWaitingLineKey), findsNothing);
    await _wait(tester, const Duration(minutes: 1));
    expect(_asked('dracula'), 1);
  });

  testWidgets('pull, button and keys ask again; also when nothing was found', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(searchRefreshKey), findsNothing);
    await _submit(tester, 'dracula');
    await tester.fling(
      find.bySubtype<ListView>().first,
      const Offset(0, 300),
      1000,
    );
    await settleSearch(tester);
    expect(_asked('dracula'), 2);
    await tester.tap(find.byKey(searchRefreshKey));
    await settleSearch(tester);
    expect(_asked('dracula'), 3);
    await tester.tap(find.byKey(searchFieldKey));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settleSearch(tester);
    expect(_asked('dracula'), 4);
    expect(searchFieldText(tester), 'dracula');

    searchScenario.port.handlers['mock-store'] = (_) async =>
        const PluginSearchPageAnswer(PluginSearchPage(items: []));
    await _submit(tester, 'zzz');
    expect(find.byKey(searchNoResultsKey), findsOneWidget);
    await tester.fling(
      find.byKey(searchNoResultsKey),
      const Offset(0, 300),
      1000,
    );
    await settleSearch(tester);
    expect(_asked('zzz'), 2);
  });

  testWidgets('switching a source off and on asks nobody again', (
    tester,
  ) async {
    pluginScenario.plugin('Fast Store');
    await open(tester);
    await _submit(tester, 'dracula');
    for (var i = 0; i < 2; i++) {
      await openSourcesSheet(tester);
      await tester.tap(find.byKey(searchSourceToggleKey('fast-store')));
      await settleSearch(tester);
      await tester.tapAt(const Offset(5, 5));
      await settleSearch(tester);
      await _submitAgain(tester);
      expect(
        find.byKey(searchSectionHeaderKey('fast-store')),
        i == 0 ? findsNothing : findsOneWidget,
      );
    }
    expect(_asked('dracula'), 1);
    expect(_asked('dracula', id: 'fast-store'), 1);
  });

  testWidgets('an update, an account, a setting and a secret that change, and '
      'memory pressure, ask again', (tester) async {
    final plugin = pluginScenario.plugin('Mock Store');
    pluginScenario.plugin('Fast Store');
    await open(tester);
    await _submit(tester, 'dracula');

    var count = 1;
    Future<void> asksAgain(String why, {int others = 1}) async {
      await settleSearch(tester);
      await _submitAgain(tester);
      expect(_asked('dracula'), ++count, reason: why);
      expect(_asked('dracula', id: 'fast-store'), others, reason: why);
      await _submitAgain(tester);
      expect(_asked('dracula'), count, reason: 'remembered after: $why');
    }

    plugin.state = const PluginDisabledByUser();
    pluginScenario.host.announceChange();
    await settleSearch(tester);
    plugin.state = const PluginEnabled();
    pluginScenario.host.announceChange();
    await asksAgain('off and on');

    void account(PluginAccountState state) =>
        pluginScenario.host.announceAccount(
          PluginAccountChange(
            'mock-store',
            PluginAccountSnapshot(
              state: state,
              updatedAt: searchScenario.clock.now(),
            ),
          ),
        );
    account(PluginAccountState.signedIn);
    await asksAgain('signed in');
    account(PluginAccountState.signedOut);
    await asksAgain('signed out');
    // The same account read again is no change.
    searchScenario.clock.advance(const Duration(seconds: 1));
    account(PluginAccountState.signedOut);
    await settleSearch(tester);
    await _submitAgain(tester);
    expect(_asked('dracula'), count);

    _container(tester)
        .read(pluginSecretChangesProvider.notifier)
        .changed('mock-store');
    await asksAgain('secret');

    tester.binding.handleMemoryPressure();
    await asksAgain('memory pressure', others: 2);

    // This fake reports one change stream for every plugin.
    pluginScenario.settingsPort.changes.add(null);
    await asksAgain('setting', others: 3);
  });

  testWidgets('changes made on another tab count too', (tester) async {
    final plugin = pluginScenario.plugin('Mock Store');
    pluginScenario.plugin('Fast Store');
    await open(tester);
    await _submit(tester, 'dracula');

    Future<void> onAnotherTab(void Function() change) async {
      await tester.tap(find.text('Library').last);
      await settleSearch(tester);
      change();
      await settleSearch(tester);
      await tester.tap(find.text('Search').last);
      await settleSearch(tester);
      await _submitAgain(tester);
    }

    final secrets = _container(tester)
        .read(pluginSecretChangesProvider.notifier);
    await onAnotherTab(() {
      secrets
        ..changed('mock-store')
        ..changed('fast-store');
    });
    expect(_asked('dracula'), 2);
    expect(_asked('dracula', id: 'fast-store'), 2);

    await onAnotherTab(() {
      plugin.version = '9.0.0';
      pluginScenario.host.announceChange();
    });
    expect(_asked('dracula'), 3);
    expect(_asked('dracula', id: 'fast-store'), 2);

    await onAnotherTab(() {});
    expect(_asked('dracula'), 3);
  });

  testWidgets('a book added to the library marks a remembered result', (
    tester,
  ) async {
    await open(tester);
    await _submit(tester, 'dracula');
    expect(find.text('Possibly in your library'), findsNothing);
    await testLibrary.addBook('Dracula 0', author: 'Bram Stoker');
    await _submit(tester, 'emma');
    await _wait(tester, const Duration(seconds: 6));
    await _submit(tester, 'dracula');
    expect(find.text('Possibly in your library'), findsOneWidget);
    expect(_asked('dracula'), 1);
  });

  group('Link a text', () {
    final field = find.byKey(linkTextFieldKey);
    int asked(String query) =>
        searchScenario.textPort.calls.where((c) => c.query == query).length;

    testWidgets('waits, says so, remembers and refreshes like Search', (
      tester,
    ) async {
      recordAnnouncements(tester);
      addTextsPlugin('Project Gutenberg');
      await openLinkScreen(tester);
      expect(asked('Dracula Bram Stoker'), 1);
      searchA11y.said.clear();

      await tester.enterText(field, 'Carmilla');
      await _wait(tester, const Duration(milliseconds: 1900));
      expect(asked('Carmilla'), 0);
      expect(find.byKey(searchWaitingLineKey), findsOneWidget);
      expect(searchA11y.said, isEmpty);
      await _wait(tester, const Duration(milliseconds: 100));
      expect(asked('Carmilla'), 1);
      expect(searchA11y.said, [('1 text found', true)]);

      await tester.enterText(field, 'Dracula Bram Stoker');
      await _wait(tester, const Duration(minutes: 1));
      expect(asked('Dracula Bram Stoker'), 1);

      await tester.enterText(field, 'It');
      await _wait(tester, const Duration(minutes: 1));
      expect(asked('It'), 0);
      await tester.tap(find.byKey(searchNowKey));
      await settleSearch(tester);
      expect(asked('It'), 1);

      searchA11y.said.clear();
      await tester.tap(find.byKey(searchRefreshKey));
      await settleSearch(tester);
      expect(asked('It'), 2);
      expect(searchA11y.said, [('1 text found', true)]);
      await tester.fling(
        find.bySubtype<ListView>().first,
        const Offset(0, 300),
        1000,
      );
      await settleSearch(tester);
      expect(asked('It'), 3);
    });

    for (final dark in [true, false]) {
      testWidgets('the line fits 320 points at 200% text, dark: $dark', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        addTextsPlugin('Project Gutenberg');
        await openLinkScreen(tester, dark: dark, narrow: true, height: 1000);
        await tester.enterText(field, 'It');
        await _wait(tester, const Duration(seconds: 1));
        await tester.ensureVisible(find.byKey(searchNowKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        handle.dispose();
      });
    }
  });
}
