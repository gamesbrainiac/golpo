// Shared by the UI steps of the plugin-management features (task 6.11 of
// add-plugin-runtime): one scripted plugin host behind the screens' port, the
// scenario's plugins, its consent request and the entry points of the Add
// plugin screen, plus helpers that open each screen.
import 'dart:async';
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/add/offered_plugins.dart';
import 'package:golpo/features/plugins/detail/plugin_account_card.dart';
import 'package:golpo/features/plugins/detail/plugin_acquisition_history.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_report_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_text.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import 'device_fixtures.dart';
import 'fake_plugin_log_port.dart';
import 'player_ui_harness.dart';
import 'secret_settings_fake.dart';
import 'shell_harness.dart';

/// The clock of the detail screen's "Last updated" text.
final scenarioNow = DateTime.utc(2026, 12, 10, 12);

/// One plugin of the scenario, with what the screens read of it. The
/// defaults describe the mock store: an enabled first-party account plugin.
class ScenarioPlugin {
  ScenarioPlugin(this.name, {String? id})
    : id = id ?? name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-');

  final String name;
  final String id;
  String version = '1.2.0';
  PluginTrust trust = PluginTrust.firstParty;
  Set<PluginCapability> capabilities = {
    PluginCapability.search,
    PluginCapability.account,
  };
  PluginState state = const PluginEnabled();
  PluginSuspension? suspension;
  List<String> network = ['api.mockstore.test', 'cdn.mockstore.test'];
  List<String> signIn = ['login.mockstore.test'];

  /// The user's choice, as the host would have stored it.
  bool anyWebsiteAllowed = false;
  bool secureStorage = true;
  List<SettingField> settings = [];
  PluginAccountSnapshot? account;

  PluginInstallInfo get info => PluginInstallInfo(
    pluginId: id,
    name: name,
    version: version,
    trust: trust,
    publisher: 'Acme',
    capabilities: capabilities,
    networkDomains: network,
    anyWebsiteAllowed: anyWebsiteAllowed,
    signInDomains: signIn,
    usesSecureStorage: secureStorage,
    settings: settings,
  );

  PluginStatus get status => PluginStatus(
    pluginId: id,
    state: state,
    userEnabled: state is PluginEnabled,
    suspension: suspension,
  );
}

/// What the install consent screen is asked to show.
class ScenarioConsent {
  List<String> capabilities = ['search'];
  List<String> network = [];
  List<String> signIn = [];
  bool secureStorage = true;
  bool unsigned = false;

  /// The plugin's `secret` settings: key to label, in manifest order.
  final secretSettings = <String, String>{};
}

class _FakeQr implements PluginQrScanner {
  _FakeQr(this.scenario);
  final PluginScenario scenario;
  @override
  Future<String?> scan() async => scenario.qrText;
}

class _FakePicker implements PluginPackagePicker {
  _FakePicker(this.scenario);
  final PluginScenario scenario;
  @override
  Future<File?> pick() async => switch (scenario.pickedFile) {
    final name? => File('picked/$name'),
    _ => null,
  };
  @override
  Future<void> discard(File file) async {}
}

/// The state of one plugin-management scenario.
class PluginScenario {
  PluginScenario() {
    host = ScenarioHost(this);
    settingsPort = ScenarioSettingsPort(this);
  }

  late final ScenarioHost host;
  late final ScenarioSettingsPort settingsPort;
  final plugins = <ScenarioPlugin>[];
  final consent = ScenarioConsent();
  final settingsStore = InMemoryPluginSettingsStore();

  /// What the app does with the plugins it ships (`offer` in the store
  /// edition).
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;
  bool offline = false;

  /// The plugin whose row or toggle a screen reader focused.
  ScenarioPlugin? focused;

  /// The acquisition records the detail screens list (any plugin's).
  final acquisitionHistory = <AcquisitionAttempt>[];

  /// The name of the file the fake package picker hands out.
  String? pickedFile;

  /// What the fake QR scanner reads.
  String? qrText;

  /// Where the fake host install was asked to fetch from.
  final installedSources = <InstallSource>[];

  /// The built-in packages the Add plugin screen lists.
  final builtIns = ['golpo.librivox', 'golpo.gutenberg'];

  /// The plugins the store edition offers: id to name and sentence. When set,
  /// they are the built-in packages of the scenario.
  Map<String, ({String name, String sentence})> offered = const {};

  /// Ids of offered plugins whose package cannot be read.
  final damaged = <String>{};

  /// The id of the offered plugin called [name].
  String offeredId(String name) =>
      offered.entries.firstWhere((e) => e.value.name == name).key;

  /// Makes this the store edition with the three plugins of Golpo offered.
  void offerPlugins() {
    bundledPlugins = BundledPluginMode.offer;
    offered = offeredByGolpo;
  }

  /// Makes this Golpo Open, where only Audnexus waits for the user.
  void offerOpenEditionPlugins() {
    bundledPlugins = BundledPluginMode.seed;
    offered = {...offeredByGolpo, ...offeredByGolpoOpen};
  }

  /// The plugin called [name], created with the mock store's defaults.
  ScenarioPlugin plugin(String name) {
    for (final p in plugins) {
      if (p.name == name) return p;
    }
    final p = ScenarioPlugin(name);
    plugins.add(p);
    return p;
  }

  ConsentRequest consentRequest() {
    final c = consent;
    final parsed = PluginManifest.fromJson({
      'id': 'org.example.store',
      'name': 'Mock Store',
      'version': '1.2.0',
      'author': {'name': 'Example Author'},
      'description': 'Finds audiobooks.',
      // Secret settings arrived with API 1.1, any website with 1.3.
      'apiVersion': c.network.contains(anyHostPermission)
          ? '1.3'
          : c.secretSettings.isEmpty
          ? '1.0'
          : '1.1',
      'capabilities': c.capabilities,
      'permissions': {
        'network': c.network,
        if (c.signIn.isNotEmpty) 'signIn': c.signIn,
        'secureStorage': c.secureStorage,
      },
      'settings': [
        for (final e in c.secretSettings.entries)
          {'key': e.key, 'label': e.value, 'type': 'secret', 'default': ''},
      ],
      'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
    });
    final manifest = switch (parsed) {
      ManifestParsed(:final manifest) => manifest,
      _ => fail('manifest refused: $parsed'),
    };
    return ConsentRequest.of(
      manifest: manifest,
      trust: c.unsigned ? TrustLevel.unverified : TrustLevel.firstParty,
      signer: null,
      source: PackageBytesSource(const [], name: 'store.golpo'),
    );
  }

  List<Override> overrides() => [
    pluginHostPortProvider.overrideWithValue(host),
    pluginSettingsPortProvider.overrideWithValue(settingsPort),
    pluginLogPortProvider.overrideWithValue(FakePluginLogPort()),
    pluginDetailNowProvider.overrideWithValue(() => scenarioNow),
    pluginAcquisitionHistoryProvider.overrideWith(
      (ref, pluginId) async => [
        for (final a in acquisitionHistory)
          if (a.pluginId == pluginId) a,
      ],
    ),
    pluginQrScannerProvider.overrideWithValue(_FakeQr(this)),
    pluginPackagePickerProvider.overrideWithValue(_FakePicker(this)),
    pluginInstallEntryProvider.overrideWith(
      (ref) => PluginInstallEntry(
        consent: ref.watch(pluginConsentHookProvider),
        urlSource: _ScenarioUrlSource.new,
        install: (source, consent) async {
          installedSources.add(source);
          // The host fetched and validated the package; it now asks the
          // user, through the app's own consent hook.
          await consent(consentRequest());
          return const InstallCancelled(
            InstallCancelReason.declined,
            InstallStage.consent,
          );
        },
      ),
    ),
  ];
}

/// What the shipped index lists, in short.
const offeredByGolpo = {
  'org.golpo.librivox': (
    name: 'LibriVox',
    sentence: 'Free public-domain audiobooks from the LibriVox catalogue.',
  ),
  'org.golpo.openlibrary': (
    name: 'Open Library',
    sentence: 'Book descriptions, authors, dates and covers.',
  ),
  'org.golpo.gutenberg': (
    name: 'Project Gutenberg',
    sentence: 'Searches a copy of the Project Gutenberg catalogue.',
  ),
};

/// What Golpo Open offers beside its built-in plugins.
const offeredByGolpoOpen = {
  'org.golpo.audnexus': (
    name: 'Audnexus',
    sentence: 'Narrators, series, length and covers of audiobooks.',
  ),
};

/// The websites the Audnexus plugin asks for.
const audnexusWebsites = ['api.audnex.us', 'm.media-amazon.com'];

/// What the consent sheet is asked to show for an offered plugin.
ConsentRequest offeredConsentRequest(String id, String name) {
  final parsed = PluginManifest.fromJson({
    'id': id,
    'name': name,
    'version': '1.0.0',
    'author': {'name': 'Golpo'},
    'description': 'Finds books.',
    'apiVersion': '1.3',
    'capabilities': ['search', 'source'],
    'permissions': {
      'network': offeredByGolpoOpen.containsKey(id)
          ? audnexusWebsites
          : ['librivox.org', anyHostPermission],
      'secureStorage': false,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  final manifest = switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
  return ConsentRequest.of(
    manifest: manifest,
    trust: TrustLevel.firstParty,
    signer: null,
    source: PackageBytesSource(const [], name: '$id.golpo'),
  );
}

class _ScenarioUrlSource implements InstallSource {
  _ScenarioUrlSource(this.url);
  final Uri url;
  @override
  InstallSourceKind get kind => InstallSourceKind.url;
  @override
  String get origin => url.toString();
  @override
  Stream<List<int>> open() => const Stream.empty();
}

/// The host behind the screens' port: the scenario's plugins.
class ScenarioHost
    implements PluginHostPort, OfferedPluginPort, PluginAnyWebsitePort {
  ScenarioHost(this.scenario);

  final PluginScenario scenario;
  @override
  BundledPluginMode get bundledPlugins => scenario.bundledPlugins;

  @override
  Stream<void> get pluginChanges => _changes.stream;

  final _changes = StreamController<void>.broadcast();

  /// Tells the screens that a plugin was installed, enabled or changed.
  void announceChange() => _changes.add(null);

  /// Like the real host: a damaged package is refused before [consent] is
  /// asked, and an accepted one is installed and enabled.
  @override
  Future<BundledSeedResult> installOffered(
    String pluginId,
    ConsentHook consent,
  ) async {
    BundledSeedResult result(BundledSeedStatus status) =>
        BundledSeedResult(pluginId, '1.0.0', status);
    if (scenario.damaged.contains(pluginId)) {
      return result(BundledSeedStatus.failed);
    }
    final name = scenario.offered[pluginId]!.name;
    final decision = await consent(offeredConsentRequest(pluginId, name));
    if (decision != ConsentDecision.accept) {
      return result(BundledSeedStatus.cancelled);
    }
    scenario.plugins.add(ScenarioPlugin(name, id: pluginId));
    _changes.add(null);
    return result(BundledSeedStatus.installed);
  }

  /// While set, the list of installed plugins is still loading.
  Future<void>? pluginsGate;

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async {
    await pluginsGate;
    return [for (final p in scenario.plugins) p.info];
  }

  @override
  Future<List<PluginStatus>> statuses() async => [
    for (final p in scenario.plugins) p.status,
  ];
  @override
  Stream<PluginAccountChange> get accountChanges => _accountEvents.stream;

  final _accountEvents = StreamController<PluginAccountChange>.broadcast();

  /// Reports a sign-in, a sign-out or a new balance, as the account service
  /// does.
  void announceAccount(PluginAccountChange change) =>
      _accountEvents.add(change);
  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      scenario.plugins
          .where((p) => p.id == pluginId)
          .map((p) => p.account)
          .firstOrNull ??
      PluginAccountSnapshot.unknown;
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async {
    if (scenario.offline) {
      return GatewayFailure(
        GatewayError(code: GatewayErrorCode.network, pluginId: pluginId),
      );
    }
    return GatewaySuccess(await account(pluginId));
  }

  @override
  Stream<void> get creditAlertChanges => const Stream.empty();
  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => const [];
  @override
  Future<bool> acknowledgeCreditAlert(int id) async => false;
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async => [
    for (final MapEntry(key: id, value: o) in scenario.offered.entries)
      BundledPluginPackage(
        id: id,
        version: '1.0.0',
        name: o.name,
        description: o.sentence,
        open: () => const Stream<List<int>>.empty(),
      ),
    if (scenario.offered.isEmpty)
      for (final id in scenario.builtIns)
        BundledPluginPackage(
          id: id,
          version: '1.0.0',
          open: () => const Stream<List<int>>.empty(),
        ),
  ];
  @override
  Future<Set<String>> seededBundledIds() async => const {};
  @override
  Future<BundledSeedReport> restoreBuiltIns() async =>
      BundledSeedReport(const []);
  @override
  Future<EnableOutcome> enable(String pluginId) async => const Enabled();
  @override
  Future<DisableOutcome> disable(String pluginId) async => const Disabled();
  @override
  Future<RemoveOutcome> remove(String pluginId) async =>
      removeResult ?? RemoveNotInstalled(pluginId);

  /// Whether the choice of any website can be stored.
  bool canStoreAnyWebsite = true;

  @override
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) async {
    if (!canStoreAnyWebsite) return false;
    scenario.plugins.singleWhere((p) => p.id == pluginId).anyWebsiteAllowed =
        allowed;
    _changes.add(null);
    return true;
  }

  /// What [remove] answers (default: not installed).
  RemoveOutcome? removeResult;
}

/// The settings port over the scenario's in-memory settings store, the one
/// the plugin's `host.settings` reads.
class ScenarioSettingsPort implements PluginSettingsPort {
  ScenarioSettingsPort(this.scenario);

  final PluginScenario scenario;
  final changes = StreamController<void>.broadcast();

  @override
  Stream<void> settingsChanges(String pluginId) => changes.stream;
  @override
  Future<Map<String, Object?>> readSettings(String pluginId) =>
      scenario.settingsStore.valuesFor(pluginId);
  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async {
    scenario.settingsStore.set(pluginId, key, value);
    changes.add(null);
    return SettingWriteStatus.saved;
  }

  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async =>
      SettingWriteStatus.saved;

  /// The keychain behind the secret rows (the host's real secret store over
  /// the in-memory fake).
  late final secrets = FakeSecretSettings(
    (id) => [
      for (final p in scenario.plugins)
        if (p.id == id) ...p.settings,
    ],
  );

  @override
  Future<bool> isSecretSet(String pluginId, String key) =>
      secrets.isSet(pluginId, key);
  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) => secrets.write(pluginId, key, value);
  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) =>
      secrets.remove(pluginId, key);
}

PluginScenario? _scenario;

/// The scenario of the running test, created on first use.
PluginScenario get pluginScenario {
  if (_scenario == null) {
    final s = _scenario = PluginScenario();
    addTearDown(() async {
      _scenario = null;
      await s.settingsPort.changes.close();
    });
  }
  return _scenario!;
}

/// Whether a step already made a scenario (the Plugins screen steps that
/// need no scripted host leave it null).
bool get hasPluginScenario => _scenario != null;

/// Opens the app on [location] over the scenario's host.
Future<void> openPluginScreen(WidgetTester tester, String location) =>
    pumpGolpoApp(
      tester,
      location: location,
      overrides: pluginScenario.overrides(),
    );

/// Opens the app on the screen of [route] unless a step did already.
Future<void> ensurePluginScreen(WidgetTester tester, String route) async {
  if (!golpoAppPumped) await openPluginScreen(tester, route);
}

/// Shows the consent sheet for the scenario's request over a plain app (the
/// sheet is what is tested here), and waits for its arm delay.
Future<List<ConsentDecision>> openConsentSheet(WidgetTester tester) async {
  applyDevice(tester);
  final request = pluginScenario.consentRequest();
  final decisions = <ConsentDecision>[];
  const openKey = ValueKey('open-consent');
  await tester.pumpWidget(
    MaterialApp(
      theme: GolpoTheme.light(),
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: openKey,
              onPressed: () async {
                var accepted = false;
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  useSafeArea: true,
                  builder: (_) => ConsentSheet(
                    request: request,
                    onAccept: () => accepted = true,
                  ),
                );
                decisions.add(
                  accepted ? ConsentDecision.accept : ConsentDecision.decline,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
  await tester.tap(find.byKey(openKey));
  await tester.pumpAndSettle();
  expect(find.byKey(consentSheetKey), findsOneWidget);
  await tester.pump(consentArmDelay);
  await tester.pumpAndSettle();
  return decisions;
}

/// The Add plugin screen's route (re-exported for the steps).
const addScreenLocation = addPluginLocation;

/// The detail route of [name].
String detailLocationOf(String name) =>
    pluginDetailLocation(pluginScenario.plugin(name).id);

// ---- consent sheet ----

/// Expects [text] on the consent sheet, scrolled into view.
Future<void> showsInConsent(WidgetTester tester, String text) async {
  final finder = find.text(text);
  expect(finder, findsOneWidget, reason: text);
  await tester.ensureVisible(finder);
  await tester.pump();
}

bool _installEnabled(WidgetTester tester) =>
    tester.widget<ButtonStyleButton>(find.byKey(consentInstallKey)).onPressed !=
    null;

/// Install is off until [label] is ticked, and on after.
Future<void> installNeedsTick(WidgetTester tester, String label) async {
  expect(_installEnabled(tester), isFalse);
  final risk = find.byKey(consentRiskKey);
  expect(find.descendant(of: risk, matching: find.text(label)), findsOneWidget);
  await tester.ensureVisible(risk);
  await tester.tap(risk);
  await tester.pump();
  expect(_installEnabled(tester), isTrue);
}

/// No text of the sheet is cut off or overflows.
Future<void> consentReflows(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  final paragraphs = find.descendant(
    of: find.byKey(consentSheetKey),
    matching: find.byType(RichText),
  );
  expect(paragraphs, findsWidgets);
  for (final element in paragraphs.evaluate()) {
    final render = element.renderObject! as RenderParagraph;
    expect(
      render.didExceedMaxLines,
      isFalse,
      reason: render.text.toPlainText(),
    );
    expect(render.text.toPlainText(), isNotEmpty);
  }
  for (final domain in pluginScenario.consent.network) {
    await showsInConsent(
      tester,
      domain == anyHostPermission ? anyWebsiteLine : domain,
    );
  }
  expect(tester.takeException(), isNull);
}

// ---- detail screen ----

/// How old the "last known" account values are.
const lastKnownAge = Duration(hours: 3);

PluginAccountSnapshot signedInSnapshot(
  String name,
  int credits,
  int owned,
  Duration age,
) => PluginAccountSnapshot(
  state: PluginAccountState.signedIn,
  summary: PluginAccountSummary(
    signedIn: true,
    displayName: name,
    creditBalance: credits,
    ownedCount: owned,
  ),
  updatedAt: scenarioNow.subtract(age),
);

void expectAccountCard(
  WidgetTester tester, {
  required String name,
  required String credits,
  required String owned,
}) {
  expect(find.byKey(accountCardKey), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(accountNameKey)).data, name);
  expect(
    find.descendant(
      of: find.byKey(accountCreditsKey),
      matching: find.text(credits),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: find.byKey(accountOwnedKey),
      matching: find.text(owned),
    ),
    findsOneWidget,
  );
}

/// A declared enum setting [key] (labelled with the key, capitalised).
SettingField enumSetting(String key) => SettingField(
  key: key,
  label: '${key[0].toUpperCase()}${key.substring(1)}',
  type: SettingType.enumeration,
  defaultValue: 'us',
  options: const [
    SettingOption(value: 'us', label: 'United States'),
    SettingOption(value: 'uk', label: 'United Kingdom'),
    SettingOption(value: 'de', label: 'Germany'),
  ],
);

ScenarioPlugin _pluginWithSetting(String key) => pluginScenario.plugins
    .firstWhere((p) => p.settings.any((f) => f.key == key));

Future<void> _scrollDetailTo(WidgetTester tester, Key key) async {
  // Back to the top first: the list builds only the rows near the view.
  await tester.fling(find.byKey(detailListKey), const Offset(0, 5000), 5000);
  await tester.pumpAndSettle();
  await tester.dragUntilVisible(
    find.byKey(key),
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the detail screen until all of [finder] can be tapped.
Future<void> showInPluginDetail(WidgetTester tester, Finder finder) async {
  await tester.dragUntilVisible(
    finder,
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

/// Picks [value] for the enum setting [key] on the detail screen.
Future<void> changeSetting(
  WidgetTester tester,
  String key,
  String value,
) async {
  final plugin = _pluginWithSetting(key);
  if (!golpoAppPumped) {
    await openPluginScreen(tester, pluginDetailLocation(plugin.id));
  }
  await _scrollDetailTo(tester, settingRowKey(key));
  await tester.tap(find.byKey(settingControlKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(settingOptionKey(value)));
  await tester.pumpAndSettle();
}

Future<void> expectSettingSaved(
  WidgetTester tester,
  String key,
  String value,
) async {
  final plugin = _pluginWithSetting(key);
  final stored = await pluginScenario.settingsStore.valuesFor(plugin.id);
  expect(stored[key], value);
  final label = plugin.settings
      .firstWhere((f) => f.key == key)
      .options
      .firstWhere((o) => o.value == value)
      .label;
  expect(tester.widget<Text>(find.byKey(settingValueKey(key))).data, label);
}

/// What the plugin's `host.settings.get(key)` returns now.
Future<void> expectPluginReads(String key, String value) async {
  final scenario = pluginScenario;
  final service = PluginSettingsService(
    store: scenario.settingsStore,
    declarations: (id) => [
      for (final p in scenario.plugins)
        if (p.id == id) ...p.settings,
    ],
  );
  expect(await service.get(_pluginWithSetting(key).id, key), value);
}

/// The headings a screen reader finds while it moves down the detail list.
Future<void> expectSectionHeadings(WidgetTester tester) async {
  final seen = <String>{};
  final list = find.byKey(detailListKey);
  for (var i = 0; i < 12; i++) {
    seen.addAll(
      find.semantics
          .byFlag(SemanticsFlag.isHeader)
          .evaluate()
          .map((n) => n.label),
    );
    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
  }
  expect(
    seen,
    containsAll([
      accountHeading,
      settingsHeading,
      accessHeading,
      aboutHeading,
      activityHeading,
    ]),
  );
}

/// Every settings row reads its label, its value and whether it is the
/// default.
Future<void> expectSettingRowsSpoken(WidgetTester tester) async {
  var rows = 0;
  for (final plugin in pluginScenario.plugins) {
    for (final field in plugin.settings) {
      await _scrollDetailTo(tester, settingRowKey(field.key));
      final value = tester
          .widget<Text>(find.byKey(settingValueKey(field.key)))
          .data!;
      final spoken =
          '${field.label}, ${settingValueSpoken(value, isDefault: true)}';
      expect(find.bySemanticsLabel(spoken), findsOneWidget, reason: spoken);
      rows++;
    }
  }
  expect(rows, greaterThan(0));
}

/// The button that reads [label] is announced as one and is [points] big: the
/// report button, or else the Remove action.
Future<void> expectDetailButtonAnnounced(
  WidgetTester tester,
  String label,
  num points,
) async {
  final key = label == reportSpoken ? detailReportKey : detailRemoveKey;
  await _scrollDetailTo(tester, key);
  final node = tester.getSemantics(find.byKey(key));
  expect(node.label, label);
  final data = node.getSemanticsData();
  expect(data.flagsCollection.isButton, isTrue);
  expect(data.hasAction(SemanticsAction.tap), isTrue);
  final size = tester.getSize(find.byKey(key));
  expect(size.width, greaterThanOrEqualTo(points));
  expect(size.height, greaterThanOrEqualTo(points));
  releaseScreenReader();
}

// ---- list screen ----

Switch pluginSwitch(WidgetTester tester, String name) => tester.widget<Switch>(
  find.byKey(pluginToggleKey(pluginScenario.plugin(name).id)),
);

/// Opens the Plugins screen with the screen reader on and remembers the
/// semantics node of the row (or of its toggle) of [name] as the focus.
Future<void> focusPluginNode(
  WidgetTester tester,
  String name, {
  required bool row,
}) async {
  ensureScreenReader(tester);
  final plugin = pluginScenario.plugin(name);
  if (!golpoAppPumped) await openPluginScreen(tester, pluginsLocation);
  pluginScenario.focused = plugin;
  playerScenario.focusedNode = tester.getSemantics(
    find.byKey(row ? pluginInfoKey(plugin.id) : pluginToggleKey(plugin.id)),
  );
}

/// The row reads name, trust level and enabled state as one sentence.
Future<void> expectRowAnnounced(WidgetTester tester) async {
  final plugin = pluginScenario.focused!;
  final node = playerScenario.focusedNode!;
  expect(node.label, '${plugin.name}, ${trustSpoken(plugin.trust)}, Enabled');
  expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
  releaseScreenReader();
}

/// The focused toggle is a switch whose area is [points] big.
Future<void> expectToggleIsSwitch(WidgetTester tester, num points) async {
  final plugin = pluginScenario.focused!;
  final data = playerScenario.focusedNode!.getSemanticsData();
  expect(data.flagsCollection.isToggled, isNot(Tristate.none));
  final area = tester.getSize(
    find
        .ancestor(
          of: find.byKey(pluginToggleKey(plugin.id)),
          matching: find.byType(ConstrainedBox),
        )
        .first,
  );
  expect(area.width, greaterThanOrEqualTo(points));
  expect(area.height, greaterThanOrEqualTo(points));
  releaseScreenReader();
}

// ---- offered plugins ----

/// The texts of the entry of [name], its button apart.
Iterable<String> _offeredTexts(WidgetTester tester, String name) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(offeredEntryKey(pluginScenario.offeredId(name))),
        matching: find.byType(Text),
      ),
    )
    .map((t) => t.data!);

/// The Install button of [name].
Finder offeredInstallButton(String name) =>
    find.byKey(offeredInstallKey(pluginScenario.offeredId(name)));

/// Every offered plugin has its name, its sentence and an Install button.
void expectOfferedEntries(WidgetTester tester) {
  expect(find.text(offeredPluginsHeading), findsOneWidget);
  expect(pluginScenario.offered, hasLength(3));
  for (final o in pluginScenario.offered.values) {
    expect(_offeredTexts(tester, o.name), [
      o.name,
      o.sentence,
      offeredInstallLabel,
    ]);
    expect(
      tester.widget<FilledButton>(offeredInstallButton(o.name)).onPressed,
      isNotNull,
    );
  }
}

/// Taps Install on [name] and lets the consent sheet arm, if one opened.
Future<void> tapOfferedInstall(WidgetTester tester, String name) async {
  await tester.ensureVisible(offeredInstallButton(name));
  await tester.tap(offeredInstallButton(name));
  await tester.pumpAndSettle();
  await tester.pump(consentArmDelay);
  await tester.pumpAndSettle();
}

/// Answers the open consent sheet with the button [key].
Future<void> answerConsent(WidgetTester tester, Key key) async {
  expect(find.byKey(consentSheetKey), findsOneWidget);
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  expect(find.byKey(consentSheetKey), findsNothing);
}
