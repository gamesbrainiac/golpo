// "Update available", "Check for updates", the per-plugin switch, the
// installed-from-file note and the unsigned same-author warning (task 6.14 of
// add-plugin-runtime; spec "Updates for plugins installed from a link").
// Regenerate the goldens from `app/` with:
//   fvm flutter test --update-goldens test/features/plugins/link_update_ui_test.dart
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/detail/plugin_detail_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/list/plugin_row.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/features/plugins/providers/plugin_log_port.dart';
import 'package:golpo/features/plugins/providers/plugin_models.dart';
import 'package:golpo/features/plugins/update/link_update_port.dart';
import 'package:golpo/features/plugins/update/permission_diff_sheet.dart';
import 'package:golpo/features/plugins/update/plugin_update_section.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart';
import '../../theme/font_loader.dart';

const _unsignedWarning =
    'Golpo cannot confirm this update is from the same author';

/// Three plugins: `a` from a repository with an update, `b` from a file,
/// `c` from a link and up to date.
class _Host implements PluginHostPort, PluginUpdatePort {
  _Host({
    this.fullConsent = false,
    this.noUpdates = false,
    this.builtIn = false,
  }) {
    info = builtIn
        ? {
            'a': const PluginUpdateInfo(
              pluginId: 'a',
              kind: PluginUpdateKind.bundled,
              availableVersion: '1.3.0',
            ),
          }
        : noUpdates
        ? {}
        : {
            'a': PluginUpdateInfo(
              pluginId: 'a',
              kind: PluginUpdateKind.link,
              availableVersion: '1.3.0',
              fullConsent: fullConsent,
            ),
            'b': const PluginUpdateInfo(
              pluginId: 'b',
              kind: PluginUpdateKind.byHand,
            ),
            'c': const PluginUpdateInfo(
              pluginId: 'c',
              kind: PluginUpdateKind.link,
            ),
          };
  }

  final bool fullConsent;

  /// The host knows of no update for any plugin (bundled ones).
  final bool noUpdates;

  /// `a` is a built-in plugin whose newer version asks for new access.
  final bool builtIn;
  @override
  BundledPluginMode get bundledPlugins => BundledPluginMode.seed;
  late Map<String, PluginUpdateInfo> info;
  final changes = StreamController<void>.broadcast();
  var scheduledChecks = 0;
  final checked = <String>[];
  final switched = <(String, bool)>[];
  final decisions = <ConsentDecision>[];
  PluginUpdateCheckResult checkAnswer = const PluginUpdateCheckResult(
    'This plugin is up to date',
  );

  @override
  Stream<void> get updateChanges => changes.stream;
  @override
  Future<Map<String, PluginUpdateInfo>> updateInfo() async => info;
  @override
  Future<PluginUpdateCheckResult> checkForUpdates(String pluginId) async {
    checked.add(pluginId);
    return checkAnswer;
  }

  @override
  Future<void> checkScheduled() async => scheduledChecks++;
  @override
  Future<bool> setUpdateChecks(String pluginId, {required bool enabled}) async {
    switched.add((pluginId, enabled));
    final old = info[pluginId]!;
    info = {
      ...info,
      pluginId: PluginUpdateInfo(
        pluginId: pluginId,
        kind: old.kind,
        checksOn: enabled,
        availableVersion: old.availableVersion,
        fullConsent: old.fullConsent,
      ),
    };
    changes.add(null);
    return true;
  }

  @override
  Future<PluginUpdateApplyResult> applyUpdate(
    String pluginId,
    ConsentHook consent,
  ) async {
    final decision = await consent(_request(fullConsent: fullConsent));
    decisions.add(decision);
    if (builtIn && decision == ConsentDecision.accept) {
      info = {};
      changes.add(null);
    }
    return decision == ConsentDecision.accept
        ? const PluginUpdateApplyResult(
            'Updated Mock Store to 1.3.0',
            updated: true,
          )
        : const PluginUpdateApplyResult(
            'The update was cancelled and nothing was changed',
          );
  }

  @override
  Stream<void> get pluginChanges => const Stream.empty();
  @override
  Stream<PluginAccountChange> get accountChanges => const Stream.empty();
  @override
  Stream<void> get creditAlertChanges => const Stream.empty();

  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => [
    for (final (id, name) in [
      ('a', 'Mock Store'),
      ('b', 'File Plugin'),
      ('c', 'Quiet Search'),
    ])
      PluginInstallInfo(
        pluginId: id,
        name: name,
        version: '1.2.0',
        trust: PluginTrust.unverified,
        publisher: 'Acme',
        capabilities: const {PluginCapability.search},
      ),
  ];

  @override
  Future<List<PluginStatus>> statuses() async => [
    for (final id in ['a', 'b', 'c'])
      PluginStatus(
        pluginId: id,
        state: const PluginEnabled(),
        userEnabled: true,
      ),
  ];

  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      PluginAccountSnapshot.unknown;
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async => const GatewaySuccess(PluginAccountSnapshot.unknown);
  @override
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  }) async => const [];
  @override
  Future<bool> acknowledgeCreditAlert(int id) async => true;
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async => const [];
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
      const RemoveNotInstalled('x');
}

final class _EmptyLogPort implements PluginLogPort {
  @override
  Stream<List<StoredPluginLog>> watchLog(String pluginId) =>
      Stream.value(const []);
  @override
  Future<List<StoredPluginLog>> exportLog(String pluginId) async => const [];
}

class _Source implements InstallSource {
  @override
  InstallSourceKind get kind => InstallSourceKind.repo;
  @override
  String get origin => 'https://github.com/acme/store-plugin';
  @override
  Stream<List<int>> open() => const Stream.empty();
}

PluginManifest _manifest(String version, List<String> network) {
  final parsed = PluginManifest.fromJson({
    'id': 'org.example.store',
    'name': 'Mock Store',
    'version': version,
    'author': {'name': 'Example Author'},
    'description': 'Finds audiobooks.',
    'apiVersion': '1.0',
    'capabilities': ['search'],
    'permissions': {'network': network, 'secureStorage': false},
    'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
  });
  return switch (parsed) {
    ManifestParsed(:final manifest) => manifest,
    _ => fail('manifest refused: $parsed'),
  };
}

ConsentRequest _request({required bool fullConsent}) {
  final before = _manifest('1.2.0', const ['api.mockstore.test']);
  final after = _manifest('1.3.0', const [
    'api.mockstore.test',
    'analytics.example.com',
  ]);
  return ConsentRequest.forUpdate(
    manifest: after,
    trust: TrustLevel.unverified,
    signer: null,
    source: _Source(),
    update: UpdateConsentDetails(
      installedVersion: '1.2.0',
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

Future<_Host> _open(
  WidgetTester tester,
  String location, {
  _Host? host,
  bool dark = true,
  double textScale = 1,
}) async {
  final h = host ?? _Host();
  addTearDown(h.changes.close);
  useDevice(tester, phone, textScale: textScale);
  tester.platformDispatcher.platformBrightnessTestValue = dark
      ? Brightness.dark
      : Brightness.light;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  await pumpGolpoApp(
    tester,
    location: location,
    overrides: [
      pluginHostPortProvider.overrideWithValue(h),
      pluginLogPortProvider.overrideWithValue(_EmptyLogPort()),
    ],
  );
  return h;
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.dragUntilVisible(
    f,
    find.byKey(detailListKey),
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

/// Lets a sheet slide in or out and its arming delay pass. The Update
/// button shows a progress indicator while the sheet is open, so the tree
/// never settles until the answer arrives.
Future<void> _pumpSheet(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _text(String t) => find.text(t);

void main() {
  setUpAll(loadGolpoFonts);

  group('plugin list', () {
    testWidgets('shows Update available only on the plugin with an update', (
      tester,
    ) async {
      await _open(tester, pluginsLocation);
      expect(find.byKey(pluginUpdateAvailableKey('a')), findsOneWidget);
      expect(find.byKey(pluginUpdateAvailableKey('b')), findsNothing);
      expect(find.byKey(pluginUpdateAvailableKey('c')), findsNothing);
      expect(_text('Update available'), findsOneWidget);
    });

    testWidgets('the scheduled check runs once when the list opens', (
      tester,
    ) async {
      final host = await _open(tester, pluginsLocation);
      expect(host.scheduledChecks, 1);
      expect(host.checked, isEmpty);
    });

    testWidgets('the row announces the update with name and trust', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, pluginsLocation);
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('a'))).label,
        'Mock Store, unverified plugin, Enabled. Update available',
      );
      expect(
        tester.getSemantics(find.byKey(pluginInfoKey('c'))).label,
        'Quiet Search, unverified plugin, Enabled',
      );
      handle.dispose();
    });

    testWidgets('a plugin without an update source has no update label', (
      tester,
    ) async {
      await _open(tester, pluginsLocation, host: _Host(noUpdates: true));
      expect(find.byKey(pluginUpdateAvailableKey('a')), findsNothing);
    });
  });

  group('plugin detail', () {
    testWidgets('a link plugin shows the update, the check and the switch', (
      tester,
    ) async {
      await _open(tester, pluginDetailLocation('a'));
      await _scrollTo(tester, find.byKey(updateSectionKey));
      expect(find.byKey(updateAvailableDetailKey), findsOneWidget);
      expect(_text('Version 1.3.0 is available'), findsOneWidget);
      expect(find.byKey(updateButtonKey), findsOneWidget);
      expect(find.byKey(checkForUpdatesKey), findsOneWidget);
      expect(find.byKey(updateChecksSwitchKey), findsOneWidget);
      // Nothing installs until the user taps Update.
      expect(find.byKey(updateUnsignedNoteKey), findsNothing);
    });

    testWidgets('Check for updates asks the host and shows the answer', (
      tester,
    ) async {
      final host = await _open(tester, pluginDetailLocation('c'));
      await _scrollTo(tester, find.byKey(checkForUpdatesKey));
      expect(find.byKey(updateButtonKey), findsNothing);
      await tester.tap(find.byKey(checkForUpdatesKey));
      await tester.pumpAndSettle();
      expect(host.checked, ['c']);
      expect(
        tester.widget<Text>(find.byKey(updateResultKey)).data,
        'This plugin is up to date',
      );
    });

    testWidgets('the switch turns update checks off and disables the check', (
      tester,
    ) async {
      final host = await _open(tester, pluginDetailLocation('c'));
      await _scrollTo(tester, find.byKey(updateChecksSwitchKey));
      await tester.tap(find.byKey(updateChecksSwitchKey));
      await tester.pumpAndSettle();
      expect(host.switched, [('c', false)]);
      expect(
        tester.widget<Switch>(find.byKey(updateChecksSwitchKey)).value,
        isFalse,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(checkForUpdatesKey)).onPressed,
        isNull,
      );
    });

    testWidgets('a file plugin says updates are installed by hand', (
      tester,
    ) async {
      await _open(tester, pluginDetailLocation('b'));
      await _scrollTo(tester, find.byKey(updatedByHandKey));
      expect(
        tester.widget<Text>(find.byKey(updatedByHandKey)).data,
        'Updates for this plugin must be installed by hand.',
      );
      expect(find.byKey(checkForUpdatesKey), findsNothing);
      expect(find.byKey(updateChecksSwitchKey), findsNothing);
      expect(find.byKey(updateButtonKey), findsNothing);
    });

    testWidgets('a plugin without an update source has no update controls', (
      tester,
    ) async {
      await _open(
        tester,
        pluginDetailLocation('a'),
        host: _Host(noUpdates: true),
      );
      expect(find.byKey(updateSectionKey), findsNothing);
      expect(find.byKey(updatedByHandKey), findsNothing);
    });

    testWidgets('a built-in plugin offers its newer version, '
        'and says when it was updated', (tester) async {
      final host = await _open(
        tester,
        pluginDetailLocation('a'),
        host: _Host(builtIn: true),
      );
      await _scrollTo(tester, find.byKey(updateButtonKey));
      expect(_text('Update available'), findsOneWidget);
      expect(_text('Version 1.3.0 is available'), findsOneWidget);
      // It came with the app: there is nothing to check.
      expect(find.byKey(checkForUpdatesKey), findsNothing);
      expect(find.byKey(updateChecksSwitchKey), findsNothing);
      await tester.tap(find.byKey(updateButtonKey));
      await _pumpSheet(tester);
      expect(_text('New: can contact analytics.example.com'), findsOneWidget);
      expect(host.decisions, isEmpty);
      await tester.tap(find.byKey(diffUpdateKey));
      await _pumpSheet(tester);
      expect(host.decisions, [ConsentDecision.accept]);
      expect(find.byKey(updateSectionKey), findsNothing);
      expect(_text('Updated Mock Store to 1.3.0'), findsOneWidget);
    });

    testWidgets('Update opens the permission change screen first', (
      tester,
    ) async {
      final host = await _open(tester, pluginDetailLocation('a'));
      await _scrollTo(tester, find.byKey(updateButtonKey));
      await tester.tap(find.byKey(updateButtonKey));
      await _pumpSheet(tester);
      expect(_text('New: can contact analytics.example.com'), findsOneWidget);
      expect(host.decisions, isEmpty);
      // Declining leaves everything as it was.
      await tester.tapAt(const Offset(10, 10));
      await _pumpSheet(tester);
      expect(host.decisions, [ConsentDecision.decline]);
      expect(
        tester.widget<Text>(find.byKey(updateResultKey)).data,
        'The update was cancelled and nothing was changed',
      );
    });

    testWidgets(
      'an unsigned plugin sees the full consent with the same-author warning '
      'and must tick the risk',
      (tester) async {
        final host = await _open(
          tester,
          pluginDetailLocation('a'),
          host: _Host(fullConsent: true),
        );
        await _scrollTo(tester, find.byKey(updateUnsignedNoteKey));
        await tester.tap(find.byKey(updateButtonKey));
        await _pumpSheet(tester);
        expect(_text(_unsignedWarning), findsOneWidget);
        expect(find.byKey(consentRiskKey), findsOneWidget);
        FilledButton install() =>
            tester.widget<FilledButton>(find.byKey(consentInstallKey));
        expect(install().onPressed, isNull);
        await tester.tap(find.byKey(consentRiskKey));
        await _pumpSheet(tester);
        expect(install().onPressed, isNotNull);
        await tester.tap(find.byKey(consentInstallKey));
        await _pumpSheet(tester);
        await tester.pumpAndSettle();
        expect(host.decisions, [ConsentDecision.accept]);
        expect(
          tester.widget<Text>(find.byKey(updateResultKey)).data,
          'Updated Mock Store to 1.3.0',
        );
      },
    );

    testWidgets('semantics: toggle, 44 pt targets and a labelled Update', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _open(tester, pluginDetailLocation('a'));
      await _scrollTo(tester, find.byKey(updateButtonKey));
      for (final key in [updateButtonKey, checkForUpdatesKey]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
      final switchSize = tester.getSize(
        find
            .ancestor(
              of: find.byKey(updateChecksSwitchKey),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(switchSize.height, greaterThanOrEqualTo(44));
      expect(
        tester.getSemantics(find.byKey(updateButtonKey)).label,
        'Update Mock Store',
      );
      final node = tester.getSemantics(
        find
            .ancestor(
              of: find.byKey(updateChecksSwitchKey),
              matching: find.byType(Semantics),
            )
            .first,
      );
      final data = node.getSemanticsData();
      expect(data.label, 'Check for updates automatically');
      expect(data.flagsCollection.isToggled, Tristate.isTrue);
      expect(
        tester.getSemantics(find.byKey(updateAvailableDetailKey)).label,
        'Update available. Version 1.3.0 is available',
      );
      handle.dispose();
    });

    testWidgets('200% text scale has no overflow on the detail screen', (
      tester,
    ) async {
      await _open(
        tester,
        pluginDetailLocation('a'),
        host: _Host(fullConsent: true),
        textScale: 2,
      );
      await _scrollTo(tester, find.byKey(updateSectionKey));
      await tester.tap(find.byKey(checkForUpdatesKey));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('200% text scale has no overflow on the list', (tester) async {
      await _open(tester, pluginsLocation, textScale: 2);
      expect(find.byKey(pluginUpdateAvailableKey('a')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('goldens', () {
    for (final (name, dark) in [('dark', true), ('light', false)]) {
      testWidgets('the list row in $name theme', tags: ['golden'], (
        tester,
      ) async {
        await _open(tester, pluginsLocation, dark: dark);
        await expectLater(
          find.byKey(pluginRowKey('a')),
          matchesGoldenFile('goldens/link_update_list_$name.png'),
        );
      });

      testWidgets('the update card in $name theme', tags: ['golden'], (
        tester,
      ) async {
        await _open(
          tester,
          pluginDetailLocation('a'),
          host: _Host(fullConsent: true),
          dark: dark,
        );
        await _scrollTo(tester, find.byKey(updateSectionKey));
        await expectLater(
          find.byKey(updateSectionKey),
          matchesGoldenFile('goldens/link_update_detail_$name.png'),
        );
      });

      testWidgets(
        'the installed-from-file note in $name theme',
        tags: ['golden'],
        (tester) async {
          await _open(tester, pluginDetailLocation('b'), dark: dark);
          await _scrollTo(tester, find.byKey(updateSectionKey));
          await expectLater(
            find.byKey(updateSectionKey),
            matchesGoldenFile('goldens/link_update_file_$name.png'),
          );
        },
      );
    }
  });
}
