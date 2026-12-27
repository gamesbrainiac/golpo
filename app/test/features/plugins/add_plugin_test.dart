import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/add/add_plugin_screen.dart';
import 'package:golpo/features/plugins/list/plugin_list_screen.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/device_fixtures.dart';
import '../../support/shell_harness.dart';

BundledPluginPackage _package(String id, String version, {String? name}) =>
    BundledPluginPackage(
      id: id,
      version: version,
      name: name,
      open: () => const Stream<List<int>>.empty(),
    );

/// A scripted host with just what the Add plugin screen reads and does.
class AddHost implements PluginHostPort {
  AddHost({this.storeSafe = false});

  @override
  final bool storeSafe;

  List<BundledPluginPackage> packages = [];
  Set<String> seeded = {};
  List<PluginInstallInfo> infos = [];
  var restoreReport = BundledSeedReport(const []);
  Object? loadThrows;
  var restores = 0;

  @override
  Stream<void> get pluginChanges => const Stream.empty();
  @override
  Future<List<PluginInstallInfo>> installedPlugins() async => List.of(infos);
  @override
  Future<List<PluginStatus>> statuses() async => const [];
  @override
  Future<List<BundledPluginPackage>> bundledPackages() async {
    if (loadThrows != null) throw loadThrows!;
    return List.of(packages);
  }

  @override
  Future<Set<String>> seededBundledIds() async => Set.of(seeded);
  @override
  Future<BundledSeedReport> restoreBuiltIns() async {
    restores++;
    return restoreReport;
  }

  @override
  Stream<PluginAccountChange> get accountChanges => const Stream.empty();
  @override
  Future<PluginAccountSnapshot> account(String pluginId) async =>
      PluginAccountSnapshot.unknown;
  @override
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(
    String pluginId,
  ) async => const GatewaySuccess(PluginAccountSnapshot.unknown);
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
  Future<EnableOutcome> enable(String pluginId) async => const Enabled();
  @override
  Future<DisableOutcome> disable(String pluginId) async => const Disabled();
  @override
  Future<RemoveOutcome> remove(String pluginId) async =>
      const RemoveNotInstalled('x');
}

PluginInstallInfo _info(String id, String name, String version) =>
    PluginInstallInfo(
      pluginId: id,
      name: name,
      version: version,
      trust: PluginTrust.firstParty,
      publisher: 'Golpo',
      capabilities: const {PluginCapability.search},
    );

void _catalog(AddHost h) {
  h
    ..packages = [
      _package('golpo.librivox', '1.0.0', name: 'LibriVox'),
      _package('golpo.gutenberg', '1.1.0'),
      _package('golpo.extra', '1.0.0'),
    ]
    ..seeded = {'golpo.librivox', 'golpo.gutenberg'}
    ..infos = [_info('golpo.gutenberg', 'Project Gutenberg', '1.0.0')];
}

Future<AddHost> _open(
  WidgetTester tester, {
  bool storeSafe = false,
  void Function(AddHost host)? setUp,
}) async {
  final host = AddHost(storeSafe: storeSafe);
  (setUp ?? _catalog)(host);
  await pumpGolpoApp(
    tester,
    location: addPluginLocation,
    overrides: [pluginHostPortProvider.overrideWithValue(host)],
  );
  return host;
}

void main() {
  for (final storeSafe in [false, true]) {
    final flavour = storeSafe ? 'store' : 'sideload';
    group('$flavour flavour', () {
      testWidgets('lists the built-in plugins with their install state', (
        tester,
      ) async {
        await _open(tester, storeSafe: storeSafe);
        String status(String id) =>
            tester.widget<Text>(find.byKey(builtInStatusKey(id))).data!;
        expect(status('golpo.gutenberg'), 'Installed, update available');
        expect(status('golpo.librivox'), 'Removed');
        expect(status('golpo.extra'), 'Not installed');
        expect(find.text('Project Gutenberg'), findsOneWidget);
        // Not installed: shown by its name, not by its id.
        expect(find.text('LibriVox'), findsOneWidget);
        expect(find.text('golpo.librivox'), findsNothing);
        expect(find.text('Version 1.0.0'), findsWidgets);
      });

      testWidgets('"Restore built-in plugins" restores and says so', (
        tester,
      ) async {
        final host = await _open(
          tester,
          storeSafe: storeSafe,
          setUp: (h) {
            _catalog(h);
            h.restoreReport = BundledSeedReport([
              const BundledSeedResult(
                'golpo.librivox',
                '1.0.0',
                BundledSeedStatus.installed,
              ),
            ]);
          },
        );
        await tester.tap(find.byKey(addPluginRestoreKey));
        await tester.pumpAndSettle();
        expect(host.restores, 1);
        expect(find.text('Built-in plugins restored'), findsOneWidget);
      });

      testWidgets('the restore failure message is shown', (tester) async {
        final host = await _open(tester, storeSafe: storeSafe);
        host.restoreReport = BundledSeedReport([
          const BundledSeedResult(
            'golpo.librivox',
            '1.0.0',
            BundledSeedStatus.failed,
          ),
        ]);
        await tester.tap(find.byKey(addPluginRestoreKey));
        await tester.pumpAndSettle();
        expect(
          find.text("Some built-in plugins couldn't be restored"),
          findsOneWidget,
        );
      });

      testWidgets('the link entry area is hidden only in store mode', (
        tester,
      ) async {
        await _open(tester, storeSafe: storeSafe);
        expect(
          find.byKey(addPluginLinkAreaKey),
          storeSafe ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Install from a link'),
          storeSafe ? findsNothing : findsOneWidget,
        );
        expect(find.byKey(addPluginRestoreKey), findsOneWidget);
      });
    });
  }

  testWidgets('targets are 48 dp and rows announce state', (tester) async {
    final handle = tester.ensureSemantics();
    await _open(tester);
    expect(
      tester.getSize(find.byKey(addPluginRestoreKey)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byKey(addPluginBackKey)).shortestSide,
      greaterThanOrEqualTo(48),
    );
    expect(
      find.bySemanticsLabel(
        'Project Gutenberg, built-in plugin, Installed, update available, '
        'Version 1.0.0',
      ),
      findsOneWidget,
    );
    expect(
      tester.getSemantics(find.byKey(addPluginRestoreKey)),
      matchesSemantics(
        label: 'Restore built-in plugins',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a host that cannot start is explained, without a retry', (
    tester,
  ) async {
    final host = AddHost()..loadThrows = StateError('boom');
    await pumpGolpoApp(
      tester,
      location: addPluginLocation,
      overrides: [pluginHostPortProvider.overrideWithValue(host)],
    );
    expect(find.byKey(addPluginErrorKey), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('large text on a phone has no overflow', (tester) async {
    useDevice(tester, phone, size: const Size(320, 640), textScale: 2);
    await _open(tester);
    expect(tester.takeException(), isNull);
    await tester.dragUntilVisible(
      find.byKey(addPluginLinkAreaKey),
      find.byType(ListView),
      const Offset(0, -200),
    );
    expect(tester.takeException(), isNull);
  });
}
