// Shared by the Search tab test and the unified-search screen steps (task 1.10
// of add-search-and-downloads): the real coordinator, library source and
// history over the in-memory test library, with a scripted plugin port, a
// fake clock (the debounce and the deadlines never use real timers) and a
// fake connectivity.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo/features/search/search_covers.dart';
import 'package:golpo/features/search/search_filters.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/features/search/search_result_row.dart';
import 'package:golpo/features/search/search_results.dart';
import 'package:golpo/features/search/search_screen.dart';
import 'package:golpo/features/search/search_sources_sheet.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_core/search/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'library_harness.dart';
import 'plugin_host_harness.dart';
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

/// One call the scripted text port received.
class TextSearchCall {
  TextSearchCall(this.pluginId, this.query, this.page, this.cancel);

  final String pluginId;
  final String query;
  final String? page;
  final CancelToken cancel;
}

/// A texts search port the scenario scripts per plugin id (the fake texts
/// source: no plugin host, no network). A plugin answers at once with one
/// "Dracula" text unless [handlers] says otherwise.
class ScriptedTextPort implements TextSearchPort {
  final calls = <TextSearchCall>[];
  final handlers =
      <String, Future<TextSearchAnswer> Function(TextSearchCall)>{};

  @override
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  ) {
    final call = TextSearchCall(pluginId, query, page, cancel);
    calls.add(call);
    final handler = handlers[pluginId];
    if (handler != null) return handler(call);
    return Future.value(
      textPageOf([textItem('$pluginId-0', title: 'Dracula')]),
    );
  }
}

/// A valid text item offered in [formats].
TextItem textItem(
  String id, {
  String title = 'Dracula',
  List<String> authors = const ['Bram Stoker'],
  List<TextFormat> formats = const [TextFormat.epub, TextFormat.txt],
}) => TextItem(
  id: id,
  title: title,
  authors: authors,
  formats: [for (final f in formats) TextFormatOffer(format: f)],
);

/// A text page answer of [items].
TextSearchPageAnswer textPageOf(List<TextItem> items, {String? nextPage}) =>
    TextSearchPageAnswer(TextSearchPage(items: items, nextPage: nextPage));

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

/// A 1x1 PNG, the "image" a fake cover answers with.
final Uint8List tinyPng = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// The plugin host's cover download, faked. It keeps the host's contract: a
/// plugin may reach only its own allowlist (the real [DomainAllowlist]), and
/// every failure (refused, failed, over 2 MB, not an image) is null. What it
/// records is what a real network would have been asked.
class FakeCoverLoader implements SearchCoverLoader {
  /// The allowlist of each plugin id; a plugin without one reaches nothing.
  final allowlists = <String, DomainAllowlist>{};

  /// Covers the fake can serve, by address.
  final images = <Uri, Uint8List>{};

  /// Addresses whose body is over the 2 MB cap.
  final tooLarge = <Uri>{};

  /// Every address the host would have requested (inside the allowlist).
  final reached = <Uri>[];

  /// Every address the host refused before any request.
  final refused = <Uri>[];

  /// Every call, allowed or not.
  final calls = <(String, Uri)>[];

  @override
  Future<Uint8List?> load(String pluginId, Uri url) async {
    calls.add((pluginId, url));
    final allow = allowlists[pluginId];
    if (allow == null || !allow.allowsUri(url)) {
      refused.add(url);
      return null;
    }
    reached.add(url);
    if (tooLarge.contains(url)) return null;
    return images[url];
  }

  /// Whether any request went to [host].
  bool requestedHost(String host) => reached.any((u) => u.host == host);
}

/// A launcher that records the sign-ins the Search tab asked for.
class RecordingAccountLauncher implements PluginAccountLauncher {
  final signIns = <String>[];

  /// What a successful sign-in changes (nothing: a cancelled one).
  void Function()? onSignIn;

  @override
  Future<void> signIn(String pluginId) async {
    signIns.add(pluginId);
    onSignIn?.call();
  }

  @override
  Future<void> signOut(String pluginId) async {}
}

/// The state of one Search tab scenario.
class SearchScenario {
  final clock = FakeClock();
  final port = ScriptedSearchPort();
  final textPort = ScriptedTextPort();
  final connectivity = FakeSearchConnectivity();
  final covers = FakeCoverLoader();
  final launcher = RecordingAccountLauncher();

  /// The name of the chip the last chip step spoke of.
  String? chipName;

  /// The results the user opened (plugin results go to the detail hook).
  final opened = <SearchResultVm>[];

  /// The text results the user opened (they go to the text hook).
  final openedTexts = <SearchResultVm>[];

  /// The title of the row the last "shows the result" step put on screen.
  String? shownTitle;

  /// Pending answers of plugins scripted to wait, by plugin id.
  final gates = <String, Completer<PluginSearchAnswer>>{};

  /// Makes [pluginId] wait until [release] is called for it.
  void hold(String pluginId) {
    final gate = gates[pluginId] = Completer<PluginSearchAnswer>();
    port.handlers[pluginId] = (_) => gate.future;
  }

  void release(String pluginId, PluginSearchAnswer answer) =>
      gates[pluginId]!.complete(answer);

  List<Override> overrides({
    bool recordOpened = true,
    SearchConnectivity? connectivityOverride,
  }) => [
    // The app's own port over a host that did not start, or the scripted one.
    if (pluginHostStartFails)
      ...pluginHostOverrides()
    else
      pluginHostPortProvider.overrideWithValue(pluginScenario.host),
    pluginSettingsPortProvider.overrideWithValue(pluginScenario.settingsPort),
    searchPluginPortProvider.overrideWithValue(port),
    searchTextPortProvider.overrideWithValue(textPort),
    searchClockProvider.overrideWithValue(clock),
    searchConnectivityProvider.overrideWithValue(
      connectivityOverride ?? connectivity,
    ),
    searchLogProvider.overrideWithValue(null),
    searchCoverLoaderProvider.overrideWithValue(covers),
    if (recordOpened) pluginResultOpenerProvider.overrideWithValue(opened.add),
    if (recordOpened)
      textResultOpenerProvider.overrideWithValue(openedTexts.add),
    pluginAccountLauncherProvider.overrideWithValue(launcher),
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

/// Types [text] and lets the wait for plugins pass, then settles.
Future<void> typeQuery(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(searchFieldKey), text);
  await tester.pump();
  searchScenario.clock.advance(pluginQueryDelay);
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

/// Puts [name] among the plugins as a texts plugin (and not a searching one),
/// or with both capabilities when [alsoSearches].
void addTextsPlugin(String name, {bool alsoSearches = false}) {
  pluginScenario.plugin(name).capabilities = {
    PluginCapability.texts,
    if (alsoSearches) PluginCapability.search,
  };
}

/// The texts plugin [name] answering exactly [items]; the Search tab is
/// opened over it and searches "dracula". The first item becomes the
/// scenario's shown row.
Future<void> showTextItems(
  WidgetTester tester,
  List<TextItem> items, {
  String source = 'Project Gutenberg',
}) async {
  addTextsPlugin(source);
  searchScenario.textPort.handlers[pluginScenario.plugin(source).id] = (
    _,
  ) async => textPageOf(items);
  searchScenario.shownTitle = items.first.title;
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}

/// Seeds [count] library books titled "Dracula N" so a library search for
/// "dracula" has rows to scroll.
Future<void> seedDraculaBooks(int count) async {
  for (var i = 0; i < count; i++) {
    await testLibrary.addBook('Dracula part $i');
  }
}

/// The row of the result titled [title] (of [sourceId] when given: a library
/// book and a plugin result may share a title).
Finder searchRowFinder(String title, {String? sourceId}) =>
    find.byWidgetPredicate(
      (w) =>
          w is SearchResultRow &&
          w.result.title == title &&
          (sourceId == null || w.result.source.id == sourceId),
    );

/// The row the scenario last put on screen.
Finder get shownSearchRow => searchRowFinder(searchScenario.shownTitle!);

/// Opens the Search tab over [source] answering exactly [items], and
/// searches. [title] of the first item becomes the scenario's shown row.
Future<void> showSearchItems(
  WidgetTester tester,
  List<PluginBookItem> items, {
  String source = 'Mock Store',
}) async {
  final id = pluginScenario.plugin(source).id;
  searchScenario.port.handlers[id] = (_) async =>
      PluginSearchPageAnswer(PluginSearchPage(items: items));
  searchScenario.shownTitle = items.first.title;
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}

/// [showSearchItems] for one item from [source].
Future<void> showSearchItem(
  WidgetTester tester, {
  required String title,
  String source = 'Mock Store',
  String id = 'item-1',
  List<String> authors = const ['Bram Stoker'],
  List<String> narrators = const [],
  int? durationSeconds,
  Uri? coverUrl,
  PluginAvailability availability = const FreeAvailability(),
  List<String> tags = const [],
}) => showSearchItems(tester, [
  PluginBookItem(
    id: id,
    title: title,
    authors: authors,
    narrators: narrators,
    durationSeconds: durationSeconds,
    coverUrl: coverUrl,
    availability: availability,
    tags: tags,
  ),
], source: source);

/// Lets [pluginName] reach only [domains] for covers.
void allowCoverDomains(String pluginName, List<String> domains) {
  searchScenario.covers.allowlists[pluginScenario.plugin(pluginName).id] =
      DomainAllowlist.parse(domains);
}

/// The id a chip of [name] carries: null for "All".
String? chipSourceId(String name) => name == 'All' ? null : sourceIdOf(name);

/// Taps the chip called [name].
Future<void> tapChip(WidgetTester tester, String name) async {
  searchScenario.chipName = name;
  final chip = find.byKey(searchChipKey(chipSourceId(name)));
  await tester.ensureVisible(chip);
  await tester.pump();
  await tester.tap(chip);
  await settleSearch(tester);
}

/// Whether the chip called [name] is the selected one.
bool chipIsSelected(WidgetTester tester, String name) => tester
    .widget<ChoiceChip>(
      find.descendant(
        of: find.byKey(searchChipKey(chipSourceId(name))),
        matching: find.byType(ChoiceChip),
      ),
    )
    .selected;

/// Opens the Search tab (when not open yet) and the sources sheet.
Future<void> openSourcesSheet(WidgetTester tester) async {
  if (!golpoAppPumped) await openSearchTab(tester);
  await tester.tap(find.byKey(searchSourcesButtonKey));
  await settleSearch(tester);
  expect(find.byKey(searchSourcesSheetKey), findsOneWidget);
}

/// Opens the Search tab over one library book and the plugin [name] (five
/// results) and searches "dracula".
Future<void> showLibraryAndPluginResults(
  WidgetTester tester,
  String name,
) async {
  await testLibrary.addBook('Dracula', author: 'Bram Stoker');
  addSearchPlugin(name);
  await openSearchTab(tester);
  await typeQuery(tester, 'dracula');
}
