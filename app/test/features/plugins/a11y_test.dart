// Accessibility pass for every plugin screen and sheet (task 6.10 of
// add-plugin-runtime; openspec config: screen reader labels, 44 pt targets,
// text scaling). Each state is opened at 200% text size in the dark and the
// light theme and checked for: a label on every tap target, targets of at
// least 44 by 44 pt, text contrast, no overflow, and (for sheets) a reading
// order that starts at the title and ends at the actions. Each state also has
// a golden. Regenerate them from the `app/` directory with:
//   fvm flutter test --update-goldens test/features/plugins/a11y_test.dart
import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:io' show File;
import 'dart:typed_data';
import 'dart:ui' show CheckedState, Tristate;

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/row_actions.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/add/install_source_controls.dart';
import 'package:golpo/features/plugins/add/install_sources.dart';
import 'package:golpo/features/plugins/confirm/spend_confirmation_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_text.dart';
import 'package:golpo/features/plugins/detail/plugin_remove_dialog.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_section.dart';
import 'package:golpo/features/plugins/detail/plugin_settings_text.dart';
import 'package:golpo/features/plugins/enrichment/candidate_sheet.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/log/log_entry_screen.dart';
import 'package:golpo/features/plugins/log/log_exporter.dart';
import 'package:golpo/features/plugins/log/log_options.dart';
import 'package:golpo/features/plugins/log/plugin_log_screen.dart';
import 'package:golpo/features/plugins/log/plugin_log_text.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/providers/plugin_settings_port.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_sheet.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_warning_sheet.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/link_update_text.dart';
import 'package:golpo/theme/golpo_theme.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/candidate_harness.dart';
import '../../support/device_fixtures.dart';
import '../../support/fake_plugin_log_port.dart';
import '../../support/library_harness.dart';
import '../../support/manifest_install_harness.dart';
import '../../support/plugin_log_harness.dart';
import '../../support/shell_harness.dart';
import '../../support/sign_in_harness.dart';
import '../../theme/font_loader.dart';

final _now = DateTime.utc(2026, 12, 10, 12);
const _themes = [('dark', true), ('light', false)];

// ---------------------------------------------------------------- the audit

/// Runs every check on what is on screen, then compares the golden.
///
/// [order] lists texts a screen reader must reach in this order (a sheet's
/// title, then its body, then its actions). With [scroller] the checks and a
/// second golden (`<name>_end`) repeat once it is scrolled to its end.
Future<void> _audit(
  WidgetTester tester,
  String name,
  bool dark, {
  List<String> order = const [],
  Finder? scroller,
}) async {
  final handle = tester.ensureSemantics();
  final suffix = dark ? 'dark' : 'light';
  Future<void> guidelines(String part, {bool contrast = true}) async {
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '$part overflows');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    // The project's rule is 44 by 44 pt (not Android's 48 dp).
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    // The contrast check samples the pixels of a node's whole rectangle, so
    // it misreads text that a scroll view clips half way; mid-scroll steps
    // skip it (the first and the last view are checked in full).
    if (contrast) {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
    }
    _expectStateAnnounced(tester);
  }

  Future<void> golden(String part) => expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('goldens/a11y_${part}_$suffix.png'),
  );

  try {
    await guidelines(name);
    if (order.isNotEmpty) _expectReadingOrder(tester, order);
    await golden(name);
    if (scroller != null) {
      // Walk down the whole page so every row is built and checked once.
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scroller, matching: find.byType(Scrollable)).first,
      );
      var last = -1.0;
      while (scrollable.position.pixels != last) {
        last = scrollable.position.pixels;
        await tester.drag(scroller, const Offset(0, -500));
        await guidelines(
          '$name scrolled to ${scrollable.position.pixels}',
          contrast: false,
        );
      }
      await guidelines('${name}_end');
      await golden('${name}_end');
    }
  } finally {
    handle.dispose();
  }
}

/// The labels a screen reader visits, in order.
List<String> _traversal(WidgetTester tester) => [
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    if (node.label.isNotEmpty) node.label,
];

void _expectReadingOrder(WidgetTester tester, List<String> order) {
  final labels = _traversal(tester);
  var from = 0;
  for (final part in order) {
    final at = labels.indexWhere((l) => l.contains(part), from);
    expect(
      at,
      isNonNegative,
      reason: 'reading order: "$part" not reached after index $from in $labels',
    );
    from = at + 1;
  }
}

/// Every switch and checked item says its state.
void _expectStateAnnounced(WidgetTester tester) {
  for (final node in tester.semantics.simulatedAccessibilityTraversal()) {
    final data = node.getSemanticsData();
    final isToggle =
        data.flagsCollection.isToggled != Tristate.none ||
        data.flagsCollection.isChecked != CheckedState.none;
    if (isToggle) {
      expect(
        data.label.isNotEmpty,
        isTrue,
        reason: 'a switch or check box without a label',
      );
    }
  }
}

// ------------------------------------------------------- full-app fixtures

class _Host implements PluginHostPort, PluginUpdatePort {
  _Host({this.listFails = false, this.none = false, this.packages = const []});

  /// The store edition's host with nothing installed, offering the plugins
  /// the app ships.
  factory _Host.offering() =>
      _Host(none: true, packages: _shipped)
        ..bundledPlugins = BundledPluginMode.offer;

  final bool listFails;

  /// No plugin is installed.
  final bool none;
  final List<BundledPluginPackage> packages;
  final alerts = [
    CreditAlert(
      id: 1,
      pluginId: 'a',
      kind: CreditAlertKind.unconfirmedSpend,
      creditsLost: 2,
      balanceBefore: 5,
      balanceAfter: 3,
      confirmedCredits: 0,
      itemIds: const [],
      raisedAt: _now,
      acknowledgedAt: null,
    ),
  ];

  @override
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;
  @override
  Stream<void> get pluginChanges => const Stream.empty();
  @override
  Stream<PluginAccountChange> get accountChanges => const Stream.empty();
  @override
  Stream<void> get creditAlertChanges => const Stream.empty();
  @override
  Stream<void> get updateChanges => const Stream.empty();

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => listFails
      ? throw StateError('database closed')
      : none
      ? const []
      : [
          PluginInstallInfo(
            pluginId: 'a',
            name: 'Mock Store',
            version: '1.2.0',
            trust: PluginTrust.unverified,
            publisher: 'Acme Audio Publishing',
            capabilities: const {
              PluginCapability.search,
              PluginCapability.account,
            },
            networkDomains: const ['api.mockstore.test', 'cdn.mockstore.test'],
            signInDomains: const ['login.mockstore.test'],
            usesSecureStorage: true,
            settings: [
              SettingField(
                key: 'region',
                label: 'Region',
                type: SettingType.enumeration,
                defaultValue: 'us',
                options: const [
                  SettingOption(value: 'us', label: 'United States'),
                  SettingOption(value: 'uk', label: 'United Kingdom'),
                ],
              ),
              SettingField(
                key: 'adult',
                label: 'Show adult titles',
                type: SettingType.boolean,
                defaultValue: false,
              ),
              SettingField(
                key: 'nickname',
                label: 'Nickname',
                type: SettingType.string,
                defaultValue: 'reader',
              ),
              SettingField(
                key: 'pageSize',
                label: 'Page size',
                type: SettingType.integer,
                defaultValue: 20,
              ),
            ],
          ),
          const PluginInstallInfo(
            pluginId: 'b',
            name: 'Quiet Search',
            version: '1.0.0',
            trust: PluginTrust.firstParty,
            publisher: 'Golpo',
            capabilities: {PluginCapability.search},
          ),
          const PluginInstallInfo(
            pluginId: 'c',
            name: 'File Plugin',
            version: '0.9.0',
            trust: PluginTrust.unverified,
            publisher: 'Someone',
            capabilities: {PluginCapability.metadata},
          ),
        ];

  @override
  Future<List<PluginStatus>> statuses() async => none
      ? const []
      : [
          PluginStatus(
            pluginId: 'a',
            state: const PluginEnabled(),
            userEnabled: true,
            suspension: PluginSuspension(
              pluginId: 'a',
              reason: SuspensionReason.unexplainedCreditDrop,
              since: _now,
            ),
          ),
          const PluginStatus(
            pluginId: 'b',
            state: PluginEnabled(),
            userEnabled: true,
          ),
          const PluginStatus(
            pluginId: 'c',
            state: PluginDisabledByUser(),
            userEnabled: false,
          ),
        ];

  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      PluginAccountSnapshot(
        state: PluginAccountState.signedIn,
        summary: const PluginAccountSummary(
          signedIn: true,
          displayName: 'Reader Example',
          creditBalance: 3,
          ownedCount: 12,
        ),
        updatedAt: _now,
      );
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async => GatewaySuccess(await account(pluginId));
  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => [
    for (final a in alerts)
      if (pluginId == null || a.pluginId == pluginId) a,
  ];
  @override
  Future<bool> acknowledgeCreditAlert(int id) async => true;
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async => packages;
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
      RemoveNotInstalled(pluginId);

  @override
  Future<Map<String, PluginUpdateInfo>> updateInfo() async => {
    'a': const PluginUpdateInfo(
      pluginId: 'a',
      kind: PluginUpdateKind.link,
      availableVersion: '1.3.0',
      fullConsent: true,
    ),
    'b': const PluginUpdateInfo(pluginId: 'b', kind: PluginUpdateKind.link),
    'c': const PluginUpdateInfo(pluginId: 'c', kind: PluginUpdateKind.byHand),
  };
  @override
  Future<PluginUpdateCheckResult> checkForUpdates(String pluginId) async =>
      const PluginUpdateCheckResult('This plugin is up to date');
  @override
  Future<void> checkScheduled() async {}
  @override
  Future<bool> setUpdateChecks(
    String pluginId, {
    required bool enabled,
  }) async => true;
  @override
  Future<PluginUpdateApplyResult> applyUpdate(
    String pluginId,
    ConsentHook consent,
  ) async => const PluginUpdateApplyResult('nothing');
}

/// The plugins the app ships, with the words of its index.
final _shipped = [
  // From the sources: the bundle holds more or fewer plugins before and after
  // a release, and the pictures show these three.
  for (final e in [
    for (final id in ['librivox', 'openlibrary', 'gutenberg'])
      jsonDecode(
        File('../plugins/org.golpo.$id/manifest.json').readAsStringSync(),
      ) as Map<String, Object?>,
  ])
    BundledPluginPackage(
      id: e['id']! as String,
      // Not the shipped version: a plugin release would change the pictures.
      version: '1.0.0',
      name: e['name']! as String,
      description: e['description']! as String,
      open: () => const Stream<List<int>>.empty(),
    ),
];

class _Settings implements PluginSettingsPort {
  @override
  Stream<void> settingsChanges(String pluginId) => const Stream.empty();
  @override
  Future<Map<String, Object?>> readSettings(String pluginId) async => {
    'nickname': 'a very long nickname that wraps at large text sizes',
  };
  @override
  Future<SettingWriteStatus> writeSetting(
    String pluginId,
    String key,
    Object value,
  ) async => SettingWriteStatus.saved;
  @override
  Future<SettingWriteStatus> resetSetting(String pluginId, String key) async =>
      SettingWriteStatus.saved;
  @override
  Future<bool> isSecretSet(String pluginId, String key) async => false;
  @override
  Future<SecretWriteStatus> writeSecret(
    String pluginId,
    String key,
    String value,
  ) async => SecretWriteStatus.saved;
  @override
  Future<SecretWriteStatus> removeSecret(String pluginId, String key) async =>
      SecretWriteStatus.saved;
}

StoredPluginLog _log(int id, PluginLogLevel level, String message) =>
    StoredPluginLog(
      id: id,
      pluginId: 'a',
      time: DateTime.utc(2026, 12, 17, 14, 3, 22),
      level: level,
      message: message,
      sizeBytes: message.length,
      callId: 7,
      entryPoint: 'search',
      fieldsJson: null,
      fromHost: id.isEven,
    );

class _Exporter implements LogExporter {
  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
  }) async => true;
}

/// Opens the real app at [location] at 200% text size.
Future<void> _app(
  WidgetTester tester,
  String location, {
  required bool dark,
  List<StoredPluginLog> log = const [],
  _Host? host,
  List<Override> extra = const [],
  bool wide = false,
}) async {
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  // A tablet on its side at the normal text size, or a phone at 200%.
  if (wide) {
    useDevice(tester, tablet, landscape: true);
  } else {
    useDevice(tester, phone, textScale: 2);
  }
  await pumpGolpoApp(
    tester,
    location: location,
    overrides: [
      pluginHostPortProvider.overrideWithValue(host ?? _Host()),
      pluginSettingsPortProvider.overrideWithValue(_Settings()),
      pluginLogPortProvider.overrideWithValue(FakePluginLogPort(log)),
      pluginLogExporterProvider.overrideWithValue(_Exporter()),
      ...extra,
    ],
  );
}

// ------------------------------------------------- stand-alone sheet fixtures

Future<void> _pumpHome(
  WidgetTester tester,
  Widget home, {
  required bool dark,
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
        debugShowCheckedModeBanner: false,
        builder: (context, page) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: page!,
        ),
        home: home,
      ),
    ),
  );
}

class _FileSource implements InstallSource {
  _FileSource(this.kind, this.origin);
  @override
  final InstallSourceKind kind;
  @override
  final String origin;
  @override
  Stream<List<int>> open() => const Stream.empty();
}

PluginManifest _manifest({
  String version = '1.2.0',
  List<String> network = const ['api.mockstore.test', 'cdn.mockstore.test'],
  List<String> signIn = const ['login.mockstore.test'],
  bool secureStorage = true,
}) {
  final parsed = PluginManifest.fromJson({
    'id': 'org.example.store',
    'name': 'Mock Store',
    'version': version,
    'author': {'name': 'Example Author'},
    'description': 'Finds audiobooks.',
    'apiVersion': '1.0',
    'capabilities': ['search', 'account'],
    'permissions': {
      'network': network,
      if (signIn.isNotEmpty) 'signIn': signIn,
      'secureStorage': secureStorage,
    },
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
}

ConsentRequest _consent(InstallSource source, {bool unsigned = true}) =>
    ConsentRequest.of(
      manifest: _manifest(),
      trust: unsigned ? TrustLevel.unverified : TrustLevel.firstParty,
      signer: null,
      source: source,
    );

ConsentRequest _update({required bool fullConsent}) {
  final before = _manifest(version: '1.1.0');
  final after = _manifest(
    network: const ['api.mockstore.test', 'analytics.example.com'],
    signIn: const [],
    secureStorage: false,
  );
  return ConsentRequest.forUpdate(
    manifest: after,
    trust: TrustLevel.unverified,
    signer: null,
    source: _FileSource(InstallSourceKind.repo, 'https://github.com/a/b'),
    update: UpdateConsentDetails(
      installedVersion: '1.1.0',
      diff: PermissionDiff.between(
        before: before,
        after: after,
        trustBefore: TrustLevel.unverified,
        trustAfter: TrustLevel.unverified,
        signerBefore: null,
        signerAfter: null,
      ),
      fullConsent: fullConsent,
    ),
  );
}

const _openKey = ValueKey('a11y-open');

Widget _opener(Future<void> Function(BuildContext) open) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        key: _openKey,
        onPressed: () => open(context),
        child: const Text('Open'),
      ),
    ),
  ),
);

Future<void> _openConsent(
  WidgetTester tester,
  ConsentRequest request, {
  required bool dark,
}) async {
  await _pumpHome(
    tester,
    _opener(
      (context) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => ConsentSheet(request: request, onAccept: () {}),
      ),
    ),
    dark: dark,
  );
  await tester.tap(find.byKey(_openKey));
  await tester.pumpAndSettle();
  await tester.pump(consentArmDelay);
}

// ---------------------------------------------------- install controls

class _Lookup implements PluginRepositoryLookup {
  _Lookup(this.answer);
  final Object answer;

  @override
  Future<RepositoryRelease> latestRelease(RepositoryAddress address) async {
    if (answer is RepositoryLookupFailure) {
      throw RepositoryLookupException(answer as RepositoryLookupFailure);
    }
    return answer as RepositoryRelease;
  }

  @override
  InstallSource source(RepositoryRelease release, ReleaseAsset asset) =>
      release.source(asset, PackageFetcher());
}

const _repo = 'https://github.com/acme/store-plugin';

RepositoryRelease _release(List<String> assets) => RepositoryRelease(
  address: RepositoryAddress.tryParse(_repo)!,
  tag: 'v1.2.0',
  assets: [
    for (final a in assets) ReleaseAsset(name: a, url: 'https://x.test/$a'),
  ],
);

PluginInstallEntry _repoEntry(Object answer) => PluginInstallEntry(
  consent: (r) async => ConsentDecision.decline,
  urlSource: (url) => throw StateError('not a package link: $url'),
  repository: _Lookup(answer),
  install: (source, consent) async => const InstallCancelled(
    InstallCancelReason.declined,
    InstallStage.consent,
  ),
);

Future<void> _pumpControls(
  WidgetTester tester,
  PluginInstallEntry entry, {
  required bool dark,
}) => _pumpHome(
  tester,
  const Scaffold(
    body: SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: InstallSourceControls(),
    ),
  ),
  dark: dark,
  overrides: [pluginInstallEntryProvider.overrideWithValue(entry)],
);

Future<void> _enterLink(WidgetTester tester, String link) async {
  await tester.enterText(find.byKey(installUrlFieldKey), link);
  await tester.tap(find.byKey(installUrlButtonKey));
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------- the tests

void main() {
  setUpAll(loadGolpoFonts);

  for (final (theme, dark) in _themes) {
    group('plugin screens at 200% text, $theme theme', () {
      testWidgets('plugin list', tags: ['golden'], (tester) async {
        await _app(tester, pluginsLocation, dark: dark);
        await _audit(tester, 'list', dark, scroller: find.byKey(pluginListKey));
      });

      testWidgets('empty list, offered plugins', tags: ['golden'], (
        tester,
      ) async {
        await _app(tester, pluginsLocation, dark: dark, host: _Host.offering());
        await _audit(
          tester,
          'list_offered',
          dark,
          scroller: find.byKey(pluginListEmptyKey),
        );
      });

      testWidgets(
        'empty list, offered plugins, tablet at normal text size',
        tags: ['golden'],
        (tester) async {
          await _app(
            tester,
            pluginsLocation,
            dark: dark,
            host: _Host.offering(),
            wide: true,
          );
          await _audit(tester, 'list_offered_wide', dark);
        },
      );

      testWidgets('plugin list, host fails', tags: ['golden'], (tester) async {
        await _app(
          tester,
          pluginsLocation,
          dark: dark,
          host: _Host(listFails: true),
        );
        await _audit(tester, 'list_error', dark);
      });

      testWidgets('plugin detail', tags: ['golden'], (tester) async {
        await _app(tester, pluginDetailLocation('a'), dark: dark);
        await _audit(
          tester,
          'detail',
          dark,
          scroller: find.byKey(detailListKey),
        );
      });

      testWidgets('plugin detail, text setting editor', tags: ['golden'], (
        tester,
      ) async {
        await _app(tester, pluginDetailLocation('a'), dark: dark);
        final row = find.byKey(settingControlKey('nickname'));
        await tester.dragUntilVisible(
          find.byKey(settingRowKey('nickname')),
          find.byKey(detailListKey),
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byKey(settingsEditorFieldKey), findsOneWidget);
        await _audit(tester, 'setting_editor', dark);
      });

      testWidgets('plugin detail, option picker', tags: ['golden'], (
        tester,
      ) async {
        await _app(tester, pluginDetailLocation('a'), dark: dark);
        final row = find.byKey(settingControlKey('region'));
        await tester.dragUntilVisible(
          find.byKey(settingRowKey('region')),
          find.byKey(detailListKey),
          const Offset(0, -200),
        );
        await tester.pumpAndSettle();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byKey(settingsPickerKey), findsOneWidget);
        await _audit(tester, 'setting_picker', dark);
      });

      testWidgets('remove dialog', tags: ['golden'], (tester) async {
        await _app(tester, pluginDetailLocation('a'), dark: dark);
        await tester.drag(find.byKey(detailListKey), const Offset(0, -4000));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('Remove Mock Store'));
        await tester.pumpAndSettle();
        expect(find.byKey(removeDialogKey), findsOneWidget);
        await _audit(tester, 'remove_dialog', dark);
      });

      testWidgets('plugin log, empty', tags: ['golden'], (tester) async {
        await _app(tester, pluginLogLocation('a'), dark: dark);
        await _audit(tester, 'log_empty', dark);
      });

      testWidgets('plugin log, entries', tags: ['golden'], (tester) async {
        await _app(
          tester,
          pluginLogLocation('a'),
          dark: dark,
          log: [
            _log(1, PluginLogLevel.info, 'page 2 loaded'),
            _log(2, PluginLogLevel.warn, 'rate limited, retrying'),
            _log(3, PluginLogLevel.error, 'sign-in expired'),
          ],
        );
        await _audit(
          tester,
          'log_entries',
          dark,
          scroller: find.byKey(logListKey),
        );
      });

      final requests = [
        detailedEntry(3),
        refusedEntry(2),
        requestEntry(1, more: {'count': 3, 'until': '2026-12-17T14:05:00Z'}),
      ];

      testWidgets('plugin log, requests', tags: ['golden'], (tester) async {
        await _app(tester, pluginLogLocation('a'), dark: dark, log: requests);
        await tester.tap(find.byKey(logFilterKey(LogFilter.failed)));
        await _audit(
          tester,
          'log_requests',
          dark,
          scroller: find.byKey(logListKey),
        );
      });

      testWidgets('plugin log, options', tags: ['golden'], (tester) async {
        await _app(tester, pluginLogLocation('a'), dark: dark, log: requests);
        await tester.tap(find.byKey(logOptionsKey));
        await _audit(
          tester,
          'log_options',
          dark,
          scroller: find.byKey(logListKey),
        );
      });

      testWidgets('plugin log, one request', tags: ['golden'], (tester) async {
        await _app(tester, pluginLogLocation('a'), dark: dark, log: requests);
        await tester.scrollUntilVisible(
          find.byKey(logRowKey(3)),
          100,
          scrollable: find.descendant(
            of: find.byKey(logListKey),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.tap(find.byKey(logRowKey(3)));
        await _audit(
          tester,
          'log_entry',
          dark,
          order: ['Address', 'Status', 'Duration', 'Cause'],
          scroller: find.byKey(logEntryListKey),
        );
      });

      testWidgets('plugin log, clear question', tags: ['golden'], (
        tester,
      ) async {
        await _app(tester, pluginLogLocation('a'), dark: dark, log: requests);
        await tapLogOption(tester, logClearKey);
        await _audit(tester, 'log_clear', dark);
      });

      testWidgets('plugin log, personal data', tags: ['golden'], (
        tester,
      ) async {
        await _app(tester, pluginLogLocation('a'), dark: dark, log: requests);
        await tapLogOption(tester, logExportKey);
        await _audit(tester, 'log_personal', dark);
      });

      testWidgets('add plugin', tags: ['golden'], (tester) async {
        await _app(tester, addPluginLocation, dark: dark);
        await _audit(tester, 'add', dark);
      });

      testWidgets('add plugin, offered plugins', tags: ['golden'], (
        tester,
      ) async {
        await _app(
          tester,
          addPluginLocation,
          dark: dark,
          host: _Host.offering(),
        );
        await _audit(
          tester,
          'add_offered',
          dark,
          scroller: find.bySubtype<ListView>(),
        );
      });

      for (final (name, host) in [
        ('add_offered_wide', _Host.offering),
        ('add_wide', () => _Host(packages: _shipped)),
      ]) {
        testWidgets('$name, tablet at normal text size', tags: ['golden'], (
          tester,
        ) async {
          await _app(
            tester,
            addPluginLocation,
            dark: dark,
            host: host(),
            wide: true,
          );
          await _audit(tester, name, dark);
        });
      }

      testWidgets('add: repository not found', tags: ['golden'], (
        tester,
      ) async {
        await _pumpControls(
          tester,
          _repoEntry(RepositoryLookupFailure.noPackage),
          dark: dark,
        );
        await _enterLink(tester, _repo);
        await _audit(tester, 'add_not_found', dark);
      });

      testWidgets('add: try again', tags: ['golden'], (tester) async {
        await _pumpControls(
          tester,
          _repoEntry(RepositoryLookupFailure.unavailable),
          dark: dark,
        );
        await _enterLink(tester, _repo);
        await _audit(tester, 'add_try_again', dark);
      });

      testWidgets('add: package chooser', tags: ['golden'], (tester) async {
        await _pumpControls(
          tester,
          _repoEntry(_release(['store-a.golpo', 'store-b.golpo'])),
          dark: dark,
        );
        await _enterLink(tester, _repo);
        expect(find.byKey(installChooserKey), findsOneWidget);
        await _audit(tester, 'add_chooser', dark);
      });

      for (final (state, message) in [
        ('bundle_missing', bundleMissingMessage),
        ('other_host', bundleOtherHostMessage),
        ('hash_mismatch', damagedPackageMessage),
      ]) {
        testWidgets('add: manifest link, $state', tags: ['golden'], (
          tester,
        ) async {
          final rig = ManifestRig()..outcome = manifestOutcomeFor(message);
          await _pumpHome(
            tester,
            const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: InstallSourceControls(),
              ),
            ),
            dark: dark,
            overrides: [
              pluginInstallEntryProvider.overrideWithValue(manifestEntry(rig)),
            ],
          );
          await installFromManifestLink(tester);
          expect(manifestErrorText(tester), message);
          await _audit(tester, 'add_manifest_$state', dark);
        });
      }

      testWidgets('add: manifest file, offline', tags: ['golden'], (
        tester,
      ) async {
        final rig = ManifestRig()
          ..outcome = manifestOutcomeFor(
            PackageFetchFailure.unavailable.userMessage,
          );
        await _pumpHome(
          tester,
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: InstallSourceControls(),
            ),
          ),
          dark: dark,
          overrides: [
            pluginInstallEntryProvider.overrideWithValue(manifestEntry(rig)),
            pluginPackagePickerProvider.overrideWithValue(
              FakeManifestPicker([existingFile('manifest.json')]),
            ),
            pluginBundlePickerProvider.overrideWithValue(
              FakeManifestPicker([existingFile('plugin.js')]),
            ),
          ],
        );
        await installFromManifestFilePick(tester);
        await _audit(tester, 'add_manifest_file', dark);
      });

      testWidgets('consent sheet, file install', tags: ['golden'], (
        tester,
      ) async {
        await _openConsent(
          tester,
          _consent(_FileSource(InstallSourceKind.file, 'store.golpo')),
          dark: dark,
        );
        await _audit(
          tester,
          'consent',
          dark,
          scroller: find.byType(SingleChildScrollView).last,
          order: const [
            'Install Mock Store?',
            'What this plugin can access',
            'Cancel',
            'Install Mock Store',
          ],
        );
      });

      testWidgets('consent sheet, repository source', tags: ['golden'], (
        tester,
      ) async {
        await _openConsent(
          tester,
          _consent(_FileSource(InstallSourceKind.repo, _repo)),
          dark: dark,
        );
        await _audit(
          tester,
          'consent_repo',
          dark,
          scroller: find.byType(SingleChildScrollView).last,
        );
      });

      testWidgets('consent sheet, manifest source', tags: ['golden'], (
        tester,
      ) async {
        await _openConsent(
          tester,
          _consent(
            ManifestLinkSource(manifestTestLink, fetcher: PackageFetcher()),
          ),
          dark: dark,
        );
        await _audit(
          tester,
          'consent_manifest',
          dark,
          scroller: find.byType(SingleChildScrollView).last,
        );
      });

      for (final (name, full) in [
        ('permission_diff', false),
        ('same_author', true),
      ]) {
        testWidgets('update sheet, $name', tags: ['golden'], (tester) async {
          final key = GlobalKey<NavigatorState>();
          final controller = ConsentSheetController(navigatorKey: () => key);
          await tester.pumpWidget(Container());
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: key,
              theme: dark ? GolpoTheme.dark() : GolpoTheme.light(),
              debugShowCheckedModeBanner: false,
              builder: (context, page) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: page!,
              ),
              home: Scaffold(
                body: Center(
                  child: TextButton(
                    key: _openKey,
                    onPressed: () =>
                        controller.present(_update(fullConsent: full)),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.byKey(_openKey));
          await tester.pumpAndSettle();
          await tester.pump(consentArmDelay);
          await _audit(
            tester,
            'update_$name',
            dark,
            scroller: find.byType(SingleChildScrollView).last,
          );
        });
      }

      testWidgets('spend confirmation sheet', tags: ['golden'], (tester) async {
        const sheet = ConfirmationSheet(
          title: 'Dracula',
          pluginName: 'Mock Store',
          credits: 1,
          balanceBefore: 3,
        );
        await _pumpHome(
          tester,
          _opener(
            (context) => showSpendConfirmationSheet(
              context,
              sheet: sheet,
              trust: PluginTrust.unverified,
            ),
          ),
          dark: dark,
        );
        await tester.tap(find.byKey(_openKey));
        await tester.pumpAndSettle();
        await tester.pump(spendConfirmArmDelay);
        await _audit(
          tester,
          'spend',
          dark,
          order: const [
            'Use 1 credit for Dracula from Mock Store? Plugin: Unverified.',
            'Cancel',
            'Confirm',
          ],
        );
      });

      testWidgets('sign-in warning and sign-in sheet', tags: ['golden'], (
        tester,
      ) async {
        final h = SignInHarness(
          manifest: signInTestManifest(name: 'Mock Store'),
          trust: TrustLevel.unverified,
        );
        await h.pump(tester, textScale: 2, dark: dark);
        await h.open(tester);
        expect(find.byKey(signInWarningKey), findsOneWidget);
        await _audit(
          tester,
          'sign_in_warning',
          dark,
          order: const ['Mock Store', 'Continue to sign in'],
        );
        await tester.pump(signInWarningArmDelay);
        await tester.tap(find.byKey(signInWarningContinueKey));
        await tester.pumpAndSettle();
        expect(find.byKey(signInSheetKey), findsOneWidget);
        await _audit(
          tester,
          'sign_in',
          dark,
          order: const [
            'Cancel sign-in',
            'Sign in to Mock Store',
            'Previous page',
            'Page domain',
          ],
        );
      });

      testWidgets('candidate sheet', tags: ['golden'], (tester) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        useDevice(tester, phone, textScale: 2);
        await seedKeptCandidates('dracula', 'Open Library');
        await openCandidateSheet(tester, 'dracula', rowReviewKey);
        expect(find.byKey(candidateSheetKey), findsOneWidget);
        await _audit(tester, 'candidates', dark);
      });

      testWidgets('candidate sheet, lookup failed', tags: ['golden'], (
        tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = dark
            ? Brightness.dark
            : Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        useDevice(tester, phone, textScale: 2);
        await testLibrary.addBook('dracula');
        await openCandidateSheet(tester, 'dracula', rowFindKey);
        expect(find.byKey(candidateSheetKey), findsOneWidget);
        await _audit(tester, 'candidates_failed', dark);
      });
    });
  }

  group('what a screen reader says at 200% text', () {
    testWidgets('the list toggle is a labelled switch with its state', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _app(tester, pluginsLocation, dark: true);
      for (final (id, name, on) in [
        ('a', 'Mock Store', Tristate.isTrue),
        ('b', 'Quiet Search', Tristate.isTrue),
        ('c', 'File Plugin', Tristate.isFalse),
      ]) {
        final node = tester.getSemantics(find.byKey(pluginToggleKey(id)));
        expect(node.label, name);
        expect(node.flagsCollection.isToggled, on);
        final size = tester.getSize(find.byKey(pluginToggleKey(id)));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
      handle.dispose();
    });

    testWidgets('the detail screen has a heading per section and a labelled '
        'Remove button', (tester) async {
      final handle = tester.ensureSemantics();
      await _app(tester, pluginDetailLocation('a'), dark: true);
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
          alertsHeading,
          settingsHeading,
          accessHeading,
          aboutHeading,
          updatesHeading,
          activityHeading,
        ]),
      );
      final remove = find.bySemanticsLabel('Remove Mock Store');
      expect(remove, findsOneWidget);
      final size = tester.getSize(remove);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
      handle.dispose();
    });
  });
}
