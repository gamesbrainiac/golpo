// Shared by the book detail screen test and the book-acquisition screen steps
// (task SRD-209 of add-search-and-downloads): the real Search tab and router,
// the real controller and screen, with scripted plugin ports (details,
// account, sign-in), an in-memory audit store and the scenario's fake clock.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AxisDirection, Scrollable, SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/book_detail/plugin_sample_preview.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import 'library_harness.dart';
import 'player_harness.dart';
import 'player_ui_harness.dart';
import 'plugin_ui_harness.dart';
import 'search_harness.dart';
import 'shell_harness.dart';

/// The ports of a scenario: every answer is scripted by the scenario.
class ScriptedBookPorts implements PluginBookPorts {
  ScriptedBookPorts(this.scenario);

  final BookScenario scenario;

  @override
  late final DetailsPort details = FakeDetailsPort((title, _) async {
    scenario.detailsCalls++;
    final gate = scenario.detailsGate;
    if (gate != null) await gate.future;
    final error = scenario.detailsError;
    if (error != null) throw error;
    final d = scenario.details!;
    scenario.full[title.sourceId] = d;
    return AcquisitionDetails.fromPlugin(d);
  });

  @override
  late final AccountPort account = FakeAccountPort((title, _) async {
    final error = scenario.accountError;
    if (error != null) throw error;
    return AccountSnapshot(
      account: scenario.account,
      updatedAt: scenario.accountUpdatedAt ?? scenario.clock.now(),
    );
  });

  @override
  final FakePluginGenerations generations = FakePluginGenerations();

  @override
  late final FakeAcquirePort acquire = FakeAcquirePort.answering(
    const AcquireNotSent('unavailable'),
    generations: generations,
  );

  @override
  late final FakeEntitlementPort entitlement = FakeEntitlementPort.answering(
    const EntitlementUnknown('network'),
  );

  @override
  late final FakeSignInPort signIn = FakeSignInPort();

  @override
  AcquisitionTextRedactor get auditRedactor =>
      (_, text) => text;

  @override
  PluginBookDetails? fullDetails(PluginTitle title) =>
      scenario.full[title.sourceId];

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async =>
      scenario.allowlists[pluginId];

  @override
  Future<File?> downloadSample(
    String pluginId,
    Uri url,
    Future<void> cancelled,
  ) {
    scenario.sampleDownloads.add((pluginId, url));
    unawaited(cancelled.then((_) => scenario.sampleDownloadsEnded++));
    return scenario.sampleDownload();
  }
}

/// The state of one book detail scenario.
class BookScenario {
  BookScenario() {
    ports = ScriptedBookPorts(this);
  }

  late final ScriptedBookPorts ports;
  FakeClock get clock => searchScenario.clock;

  PluginBookDetails? details;
  Object? detailsError;
  Completer<void>? detailsGate;
  int detailsCalls = 0;
  final full = <String, PluginBookDetails>{};

  /// The network allowlist of each plugin id (the sample is checked on it).
  final allowlists = <String, DomainAllowlist>{};

  AcquisitionAccount account = const AcquisitionAccount.signedIn(balance: 5);
  DateTime? accountUpdatedAt;
  Object? accountError;

  final connectivity = FakeConnectivity();

  /// What the library holds (plugin item ids), read by the controller.
  final library = FakeLibraryLookup();

  /// Every preview backend the screen created (the second, private player).
  final samples = <FakeAudioBackend>[];

  /// Samples the host was asked to download, and how many of those were
  /// ended (stopped, left or finished).
  final sampleDownloads = <(String, Uri)>[];
  int sampleDownloadsEnded = 0;

  /// What the host's sample download answers.
  Future<File?> Function() sampleDownload = () async => null;

  /// The log entries of samples the player opened by itself: plugin, address
  /// and whether it played.
  final streamedSamples = <(String, Uri, bool)>[];

  /// Sample addresses the fake preview backend cannot open.
  final unplayable = <String>{};

  /// The audit store of the scenario; every attempt of the screen lands here.
  late final InMemoryAcquisitionAuditStore audit =
      InMemoryAcquisitionAuditStore(
        redact: (_, text) => text,
        newId: () => 'attempt-${++_attempts}',
      );
  int _attempts = 0;

  /// The download step (task SRD-214); null leaves downloads unwired.
  DownloadStarter? downloads;

  /// Added after the scenario's own overrides (for example the actions).
  final extraOverrides = <Override>[];

  /// Holds the details call until [releaseDetails].
  void holdDetails() => detailsGate = Completer<void>();

  void releaseDetails() => detailsGate!.complete();

  List<Override> overrides() => [
    ...searchScenario.overrides(recordOpened: false),
    // The real hand-off to the detail route, not the Search tab test's
    // recorder.
    pluginResultOpenerProvider.overrideWith(
      (ref) => openPluginResultOnRouter(ref.watch(rootNavigatorKeyProvider)),
    ),
    acquisitionServicesProvider.overrideWith((ref) async {
      return AcquisitionServices(
        downloads: downloads,
        audit: audit,
        ports: ports,
        pending: PendingAcquisitions(
          entitlement: ports.entitlement,
          connectivity: connectivity,
          clock: clock,
          audit: audit,
        ),
        library: library,
        connectivity: connectivity,
        clock: clock,
      );
    }),
    sampleBackendFactoryProvider.overrideWithValue(() {
      final backend = FakeAudioBackend(
        testPlayer.clock,
        missingLocations: unplayable,
      );
      samples.add(backend);
      return backend;
    }),
    streamedSampleLogProvider.overrideWithValue(
      (pluginId, url, {required played}) =>
          streamedSamples.add((pluginId, url, played)),
    ),
    ...extraOverrides,
  ];
}

BookScenario? _scenario;

/// The scenario of the running test, created on first use.
BookScenario get bookScenario {
  if (_scenario == null) {
    _scenario = BookScenario();
    addTearDown(() => _scenario = null);
  }
  return _scenario!;
}

/// Details of "Dracula" as a plugin would return them.
PluginBookDetails draculaDetails({
  String id = 'mock-store-0',
  String title = 'Dracula',
  List<String> narrators = const [],
  int? durationSeconds,
  PluginAvailability availability = const CreditAvailability(1),
  String? description,
  List<PluginChapter> chapters = const [],
  int? sizeBytes,
  List<AcquireMethod> methods = const [AcquireMethod.credit],
  Uri? sampleUrl,
}) => PluginBookDetails(
  item: PluginBookItem(
    id: id,
    title: title,
    authors: const ['Bram Stoker'],
    narrators: narrators,
    durationSeconds: durationSeconds,
    availability: availability,
  ),
  description: description,
  chapters: chapters,
  sizeBytes: sizeBytes,
  acquireMethods: methods,
  sampleUrl: sampleUrl,
);

/// Opens the Search tab, searches, and taps the result of [details] as the
/// user would: the real opener pushes the real route.
Future<void> openBookFromSearch(
  WidgetTester tester, {
  String source = 'Mock Store',
}) async {
  final d = bookScenario.details!;
  final id = pluginScenario.plugin(source).id;
  searchScenario.port.handlers[id] = (_) async =>
      PluginSearchPageAnswer(PluginSearchPage(items: [d.item]));
  searchScenario.shownTitle = d.item.title;
  await pumpGolpoApp(
    tester,
    location: AppRoutes.search,
    overrides: bookScenario.overrides(),
  );
  await typeQuery(tester, 'dracula');
  // On a short phone at large text the row can be below the fold.
  if (shownSearchRow.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      shownSearchRow,
      100,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
  }
  await tester.ensureVisible(shownSearchRow);
  await tester.pumpAndSettle();
  await tester.tap(shownSearchRow);
  await tester.pumpAndSettle();
}

/// Sets the scenario's details for [title] of [source], then opens the detail
/// screen from the Search tab.
Future<void> openBookDetail(
  WidgetTester tester, {
  required String title,
  required String source,
  List<String> narrators = const [],
  int? durationSeconds,
  String? description,
  List<PluginChapter> chapters = const [],
  Uri? sampleUrl,
  List<String> sampleDomains = const [],
}) async {
  final pluginId = pluginScenario.plugin(source).id;
  bookScenario.allowlists[pluginId] = DomainAllowlist.parse([
    ...pluginScenario.plugin(source).network,
    ...sampleDomains,
  ], allowAnyHost: true);
  bookScenario.details = draculaDetails(
    sampleUrl: sampleUrl,
    id: '${pluginScenario.plugin(source).id}-0',
    title: title,
    narrators: narrators,
    durationSeconds: durationSeconds,
    description: description,
    chapters: chapters,
  );
  await openBookFromSearch(tester, source: source);
}

/// The description the "full detail" scenarios give the book.
const scenarioDescription = 'A tale of a count in Transylvania.';

/// [count] chapters named "Chapter N" (the first one [first] when given).
List<PluginChapter> scenarioChapters(int count, {String? first}) => [
  for (var i = 1; i <= count; i++)
    PluginChapter(title: i == 1 && first != null ? first : 'Chapter $i'),
];

/// The sample address of the "cannot load" scenarios.
const brokenSampleUrl = 'https://samples.example.org/broken.mp3';

/// Opens the detail screen of [title] carrying [sample]. The plugin's
/// allowlist gets `samples.example.org` (the host the scenarios call
/// declared); [broken] makes the preview backend unable to open it. A book
/// that was playing before is playing again in the new app scope (the
/// screen's scope owns the one engine the sample pauses).
Future<void> openBookDetailWithSample(
  WidgetTester tester, {
  required String title,
  required String source,
  required String sample,
  bool broken = false,
  List<String> domains = const ['samples.example.org'],
}) async {
  final bookWasPlaying = playerScenario.loaded;
  if (bookWasPlaying) {
    // The earlier scope (library tab) is replaced by the scenario's own.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }
  if (broken) bookScenario.unplayable.add(sample);
  await openBookDetail(
    tester,
    title: title,
    source: source,
    sampleUrl: Uri.parse(sample),
    sampleDomains: domains,
  );
  if (bookWasPlaying) await playBookInScope(tester);
}

/// Starts a library book through the launcher of the running app scope (the
/// book of an earlier "a book is playing" step when there is one).
Future<void> playBookInScope(WidgetTester tester) async {
  final scenario = playerScenario;
  var books = await testLibrary.repository.listChildren(null);
  if (books.isEmpty) {
    await testLibrary.repository.createBook(
      NewBook(
        title: scenario.title,
        author: scenario.author,
        files: const [NewBookFile(relativePath: 'a.mp3', durationMs: 3600000)],
      ),
    );
    books = await testLibrary.repository.listChildren(null);
  }
  scenario.loaded = true;
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  final launcher = await container.read(playbackLauncherProvider.future);
  await launcher.open(books.first.id);
  await tester.pumpAndSettle();
}

/// The engine of the running app scope.
PlaybackEngine bookDetailEngine(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp)))
        .read(playbackEngineProvider)
        .requireValue;
