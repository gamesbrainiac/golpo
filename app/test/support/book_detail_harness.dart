// Shared by the book detail screen test and the book-acquisition screen steps
// (task SRD-209 of add-search-and-downloads): the real Search tab and router,
// the real controller and screen, with scripted plugin ports (details,
// account, sign-in), an in-memory audit store and the scenario's fake clock.
import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/acquisition/testing.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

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
  late final FakeAcquirePort acquire = FakeAcquirePort.answering(
    const AcquireNotSent('unavailable'),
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

  AcquisitionAccount account = const AcquisitionAccount.signedIn(balance: 5);
  DateTime? accountUpdatedAt;
  Object? accountError;

  final connectivity = FakeConnectivity();

  /// The audit store of the scenario; every attempt of the screen lands here.
  late final InMemoryAcquisitionAuditStore audit =
      InMemoryAcquisitionAuditStore(
        redact: (_, text) => text,
        newId: () => 'attempt-${++_attempts}',
      );
  int _attempts = 0;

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
        audit: audit,
        ports: ports,
        pending: PendingAcquisitions(
          entitlement: ports.entitlement,
          connectivity: connectivity,
          clock: clock,
          audit: audit,
        ),
        library: FakeLibraryLookup(),
        connectivity: connectivity,
        clock: clock,
      );
    }),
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
}) async {
  bookScenario.details = draculaDetails(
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
