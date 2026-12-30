import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/host_plugin_port.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/plugin_update/unknown_update_network.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Who signed a plugin, as far as the UI cares. Mirrors the host's
/// `TrustLevel` so widgets never import the host package.
enum PluginTrust { firstParty, unverified }

/// What the installed-plugin record says about a plugin, apart from its
/// run state: the inputs of the list and detail screens.
final class PluginInstallInfo {
  const PluginInstallInfo({
    required this.pluginId,
    required this.name,
    required this.version,
    required this.trust,
    required this.publisher,
    required this.capabilities,
    this.signerKeyId,
    this.iconPath,
    this.networkDomains = const [],
    this.signInDomains = const [],
    this.usesSecureStorage = false,
    this.settings = const [],
    this.anyWebsiteAllowed = false,
  });

  final String pluginId;

  /// The manifest name, as the host validated it.
  final String name;
  final String version;
  final PluginTrust trust;

  /// The manifest author's name.
  final String publisher;
  final String? signerKeyId;
  final Set<PluginCapability> capabilities;

  /// Absolute path of the installed icon file, when the plugin ships one.
  final String? iconPath;

  /// The manifest's `permissions.network`, in declared order: exact hosts and
  /// `*.example.com` patterns, already validated ASCII (the adapter copies
  /// `InstalledPlugin.manifest.permissions.network`).
  final List<String> networkDomains;

  /// Whether the user allowed the plugin any website beside
  /// [networkDomains] (`InstalledPlugin.anyWebsiteAllowed`).
  final bool anyWebsiteAllowed;

  /// The canonical sign-in hosts (`permissions.signInDomains`).
  final List<String> signInDomains;

  /// The manifest's `permissions.secureStorage`.
  final bool usesSecureStorage;

  /// The manifest's `settings` schema, in declared order (the adapter copies
  /// `InstalledPlugin.manifest.settings`).
  final List<SettingField> settings;
}

/// The one seam between the plugin screens and the plugin host.
///
/// The providers in this folder read the host only through this interface,
/// so a widget test fakes it and the screens need no knowledge of the host
/// package's constructors. The production implementation (an adapter over
/// `PluginStateService`, `InstalledPluginStore`, `PluginAccountService`,
/// `CreditLedger`, `PluginRemover`, the bundled catalog and seeder) is
/// `HostPluginPort` (`host/host_plugin_port.dart`).
///
/// Stream contract (the providers re-read on every event, so events carry no
/// payload): [pluginChanges] fires after any change of an installed plugin's
/// record, state or suspension (the host's `PluginStateService.changes`
/// merged with `PluginScheduler.suspensionChanges`, which the state service
/// does not republish); [creditAlertChanges] fires after an alert is raised
/// AND after one is acknowledged (the ledger's own `changes` stream only
/// covers raised alerts).
abstract interface class PluginHostPort {
  /// What the app does with the plugins it ships: installed at the first start
  /// (`seed`) or offered to be installed one by one (`offer`). It decides
  /// words and buttons only, never which plugins can be installed.
  BundledPluginMode get bundledPlugins;

  Stream<void> get pluginChanges;
  Future<List<PluginInstallInfo>> installedPlugins();
  Future<List<PluginStatus>> statuses();

  Stream<PluginAccountChange> get accountChanges;
  Future<PluginAccountSnapshot> account(String pluginId);
  Future<GatewayResult<PluginAccountSnapshot>> refreshAccount(String pluginId);

  Stream<void> get creditAlertChanges;
  Future<List<CreditAlert>> creditAlerts({
    String? pluginId,
    bool includeAcknowledged = false,
  });
  Future<bool> acknowledgeCreditAlert(int id);

  /// The packages the app ships, as the bundled catalog lists them.
  Future<List<BundledPluginPackage>> bundledPackages();

  /// Ids of bundled plugins that were installed once (so one that is not
  /// installed now was removed by the user).
  Future<Set<String>> seededBundledIds();
  Future<BundledSeedReport> restoreBuiltIns();

  Future<EnableOutcome> enable(String pluginId);
  Future<DisableOutcome> disable(String pluginId);
  Future<RemoveOutcome> remove(String pluginId);
}

/// Installing one of the plugins the app ships (open-store-plugins design D3).
/// The production port implements it beside [PluginHostPort].
abstract interface class OfferedPluginPort {
  /// Installs the bundled plugin [pluginId] once [consent] accepted it. The
  /// host asks only for a package that is signed by Golpo and is the one the
  /// app lists.
  Future<BundledSeedResult> installOffered(
    String pluginId,
    ConsentHook consent,
  );
}

/// The user's choice to let one plugin contact any website (allow-any-host
/// design D12). The production port implements it beside [PluginHostPort].
abstract interface class PluginAnyWebsitePort {
  /// Allows [pluginId] any website, or only the listed ones again, from its
  /// next request on. False when nothing was changed.
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed});
}

/// The plugin host as the screens see it: [DeferredPluginHostPort] over
/// `pluginHostProvider` (design W9). Tests override it with a fake.
///
/// While the host starts, reads wait (the screens show their loading state);
/// when the host could not start, they fail with
/// `PluginHostUnavailableError`, which the screens show as "Plugins could not
/// start" with the reason.
final pluginHostPortProvider = Provider<PluginHostPort>(
  (ref) => DeferredPluginHostPort(
    ref.watch(pluginHostProvider.future),
    bundledPlugins: editionBundledPlugins,
    // Updates of plugins, not of the app: the same in both editions.
    checkerFor: (host) async => LinkUpdateChecker(
      updater: host.updater,
      db: await ref.read(libraryDatabaseProvider.future),
      fetcher: PackageFetcher(),
      resolver: RepositoryResolver(),
      network: const UnknownUpdateNetwork(),
    ),
  ),
);
