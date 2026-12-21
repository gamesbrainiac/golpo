// Shared by the Search tab test and the unified-search screen steps (task 1.10
// of add-search-and-downloads): the real coordinator, library source and
// history over the in-memory test library, with a scripted plugin port, a
// fake clock (the debounce and the deadlines never use real timers) and a
// fake connectivity.
import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'plugin_ui_harness.dart';
import 'shell_harness.dart';

/// One call the scripted port received.
class SearchCall {
  SearchCall(this.pluginId, this.query, this.page, this.cancel);

  final String pluginId;
  final String query;
  final String? page;
  final CancelToken cancel;
}

/// A plugin search port the scenario scripts per plugin id.
///
/// By default a plugin answers at once with [defaultItems]; [handlers] replace
/// that for one plugin (a never-answering one, a failing one, a late one).
class ScriptedSearchPort implements PagedPluginSearchPort {
  final calls = <SearchCall>[];
  final handlers = <String, Future<PluginSearchAnswer> Function(SearchCall)>{};

  /// Calls received for [query] (all plugins), first page and later pages.
  List<SearchCall> callsFor(String query) => [
    for (final c in calls)
      if (c.query == query) c,
  ];

  @override
  Future<PluginSearchAnswer> search(
    String pluginId,
    String query,
    CancelToken cancel,
  ) => _answer(SearchCall(pluginId, query, null, cancel));

  @override
  Future<PluginSearchAnswer> searchPage(
    String pluginId,
    String query,
    String page,
    CancelToken cancel,
  ) => _answer(SearchCall(pluginId, query, page, cancel));

  Future<PluginSearchAnswer> _answer(SearchCall call) {
    calls.add(call);
    final handler = handlers[call.pluginId];
    if (handler != null) return handler(call);
    return Future.value(pageOf(5, call.pluginId));
  }
}

/// A page of [count] free books named after [pluginId].
PluginSearchPageAnswer pageOf(
  int count,
  String pluginId, {
  String? nextPage,
  int start = 0,
}) => PluginSearchPageAnswer(
  PluginSearchPage(
    items: [
      for (var i = start; i < start + count; i++)
        PluginBookItem(
          id: '$pluginId-$i',
          title: 'Dracula $i',
          authors: const ['Bram Stoker'],
          availability: const FreeAvailability(),
        ),
    ],
    nextPage: nextPage,
  ),
);

/// The state of one Search tab scenario.
class SearchScenario {
  final clock = FakeClock();
  final port = ScriptedSearchPort();
  final connectivity = FakeSearchConnectivity();

  /// Pending answers of plugins scripted to wait, by plugin id.
  final gates = <String, Completer<PluginSearchAnswer>>{};

  /// Makes [pluginId] wait until [release] is called for it.
  void hold(String pluginId) {
    final gate = gates[pluginId] = Completer<PluginSearchAnswer>();
    port.handlers[pluginId] = (_) => gate.future;
  }

  void release(String pluginId, PluginSearchAnswer answer) =>
      gates[pluginId]!.complete(answer);

  List<Override> overrides() => [
    pluginHostPortProvider.overrideWithValue(pluginScenario.host),
    searchPluginPortProvider.overrideWithValue(port),
    searchClockProvider.overrideWithValue(clock),
    searchConnectivityProvider.overrideWithValue(connectivity),
    searchLogProvider.overrideWithValue(null),
  ];
}

SearchScenario? _scenario;

/// The scenario of the running test, created on first use.
SearchScenario get searchScenario {
  if (_scenario == null) {
    final s = _scenario = SearchScenario();
    addTearDown(() async {
      _scenario = null;
      await s.connectivity.dispose();
    });
  }
  return _scenario!;
}

/// Opens the app on the Search tab over the scenario.
Future<void> openSearchTab(WidgetTester tester) => pumpGolpoApp(
  tester,
  location: AppRoutes.search,
  overrides: searchScenario.overrides(),
);

/// Types [text] and lets the debounce pass, then settles.
Future<void> typeQuery(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(searchFieldKey), text);
  await tester.pump();
  searchScenario.clock.advance(queryDebounce);
  await settleSearch(tester);
}

/// Presses the keyboard search action.
Future<void> submitQuery(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settleSearch(tester);
}

/// Lets answers, streams and rebuilds finish. The scenario clock is fake, so
/// no timer of the search is pending and this always settles.
Future<void> settleSearch(WidgetTester tester) async {
  await tester.pumpAndSettle();
}

/// The text of the search field.
String searchFieldText(WidgetTester tester) =>
    tester.widget<TextField>(find.byKey(searchFieldKey)).controller!.text;

/// The id of the source named [name] in a scenario: the library, or the
/// plugin the plugin scenario made for that name.
String sourceIdOf(String name) => name == SearchStrings.libraryName
    ? 'library'
    : pluginScenario.plugin(name).id;

/// Whether [text] is drawn inside the section of [sourceId]: below its header
/// and above the next one.
bool sectionHolds(WidgetTester tester, String sourceId, String text) {
  final header = find.byKey(searchSectionHeaderKey(sourceId));
  if (header.evaluate().isEmpty) return false;
  final top = tester.getTopLeft(header).dy;
  final headers = tester
      .widgetList(
        find.byWidgetPredicate((w) {
          final key = w.key;
          return key is ValueKey<String> &&
              key.value.startsWith('search-section:');
        }),
      )
      .map((w) => tester.getTopLeft(find.byWidget(w)).dy)
      .where((y) => y > top);
  final bottom = headers.isEmpty
      ? double.infinity
      : headers.reduce((a, b) => a < b ? a : b);
  return find.text(text).evaluate().any((e) {
    final y = tester.getTopLeft(find.byElementPredicate((x) => x == e)).dy;
    return y >= top && y < bottom;
  });
}

/// Puts [name] among the plugins that search, once.
void addSearchPlugin(String name) => pluginScenario.plugin(name);

/// Seeds [count] library books titled "Dracula N" so a library search for
/// "dracula" has rows to scroll.
Future<void> seedDraculaBooks(int count) async {
  for (var i = 0; i < count; i++) {
    await testLibrary.addBook('Dracula part $i');
  }
}
