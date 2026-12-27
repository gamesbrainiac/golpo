/// The plugin host in the app (task 8.5 of add-plugin-runtime; design
/// "App wiring", W1, W2, W3, W5, W6 and W8).
///
/// One `PluginHost` per provider scope, owned by [pluginHostProvider]. It is
/// built from the platform pieces by [buildAppPluginHost] and started after
/// the library database is open, which itself waits for the first frame:
/// `bootstrap` never reads it, so the first frame still waits only for the
/// theme and version reads. [PluginHostStarter] (in `main.dart`) reads the
/// provider once so the host starts in the background at launch; nothing of
/// the library or the player reads it, so whatever the host does (fail,
/// refuse the TEST ONLY key in a release build, take long), the library and
/// the player work.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/sign_in/sign_in_controller.dart';
import 'package:golpo/features/settings/app_info.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo/platform/plugin_trust/first_party_keys_loader.dart';
import 'package:golpo/platform/plugin_trust/revocation_list_loader.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Name of the install root's directory inside the storage root
/// (`<application support>/plugins/`, beside the library database; W6).
const pluginInstallDirectoryName = 'plugins';

/// What this edition does with the plugins it ships (open-store-plugins design
/// D3): the store edition starts without plugins and offers them, the open
/// edition installs them at its first start.
const editionBundledPlugins = golpoFlavour == Flavour.store
    ? BundledPluginMode.offer
    : BundledPluginMode.seed;

/// Writes what the host reports to the app log (the debug console; the app
/// has no log file yet). Messages are fixed text; errors carry no secrets
/// (the host redacts before reporting).
void logPluginHostProblem(String message, [Object? error, StackTrace? _]) {
  debugPrint(
    error == null
        ? 'Golpo: plugin host: $message'
        : 'Golpo: plugin host: $message: $error',
  );
}

/// The app's [PluginHost] on [database] with its packages under [root]:
/// the shipped first-party keys, revocation list and bundled catalog from
/// [bundle] (default: the root bundle), [secureStore] (default: the app's
/// `flutter_secure_storage`), the sign-in [presenter], [appVersion] for the
/// User-Agent and the app log.
///
/// [productBuild] defaults to whether this is a release build: a release
/// build holding the TEST ONLY key starts as
/// `PluginHostUnavailable(releaseKeyRefusedReason)` and installs nothing
/// (W5). [bundledPlugins] is the edition's; only tests pass another one.
PluginHost buildAppPluginHost({
  required LibraryDatabase database,
  required Directory root,
  required SignInPresenter presenter,
  required String appVersion,
  LibraryRepository? library,
  StorageRoot? storageRoot,
  AssetBundle? bundle,
  SecureKeyValueStore? secureStore,
  bool productBuild = kReleaseMode,
  BundledPluginMode bundledPlugins = editionBundledPlugins,
  PluginHostProblemSink onProblem = logPluginHostProblem,
}) {
  return PluginHost(
    database: database,
    root: root,
    firstPartyKeys: () => loadFirstPartyKeys(bundle),
    revocationList: () => loadShippedRevocationList(bundle),
    catalog: AssetBundledPluginCatalog(
      bundle: bundle,
      productBuild: productBuild,
    ),
    secureStore: secureStore ?? FlutterSecureKeyValueStore(),
    signInPresenter: presenter,
    // The scheme `app/android/app/build.gradle.kts` registers for the same
    // flavour (test/features/plugins/sign_in/sign_in_source_test.dart).
    signInFlavour: golpoFlavour.signIn,
    appVersion: appVersion,
    library: library,
    storageRoot: storageRoot,
    bundledPlugins: bundledPlugins,
    productBuild: productBuild,
    onProblem: onProblem,
  );
}

/// Builds the host on an open database and its install root.
typedef PluginHostBuilder = PluginHost Function(
  LibraryDatabase database,
  Directory root,
);

/// How [pluginHostProvider] builds its host: [buildAppPluginHost] with the
/// sign-in sheet controller (root navigator) and the app version. Tests
/// override it.
final pluginHostBuilderProvider = Provider<PluginHostBuilder>((ref) {
  final presenter = ref.watch(signInSheetControllerProvider);
  final appVersion = ref.watch(appInfoProvider).version;
  final features = ref.watch(libraryFeatureRegistryProvider);
  return (database, root) => buildAppPluginHost(
    database: database,
    root: root,
    presenter: presenter,
    appVersion: appVersion,
    // The enrichment service (W10) reads and fills book rows and writes
    // covers; [pluginHostProvider] awaited the storage root before building.
    library: DriftLibraryRepository(database, features: features),
    storageRoot: ref.read(storageRootProvider).value,
  );
});

/// The started plugin host: [PluginHostReady] or [PluginHostUnavailable]
/// with the reason, never an error state (W1). Keep-alive; started after
/// [libraryDatabaseProvider] (W2) and disposed with this provider (a
/// reopened database, for example after the library's retry, starts a new
/// host on it).
final pluginHostProvider = FutureProvider<PluginHostHandle>((ref) async {
  final LibraryDatabase database;
  final StorageRoot storage;
  try {
    database = await ref.watch(libraryDatabaseProvider.future);
    storage = await ref.watch(storageRootProvider.future);
  } on Object catch (e, s) {
    logPluginHostProblem('The library database is not open', e, s);
    return PluginHostUnavailable(startFailedReason, error: e);
  }
  if (!ref.mounted) return const PluginHostUnavailable(hostClosedReason);
  final PluginHost host;
  try {
    host = ref.read(pluginHostBuilderProvider)(
      database,
      Directory(p.join(storage.path, pluginInstallDirectoryName)),
    );
  } on Object catch (e, s) {
    logPluginHostProblem('The plugin host could not be built', e, s);
    return PluginHostUnavailable(startFailedReason, error: e);
  }
  ref.onDispose(() => unawaited(host.dispose()));
  final handle = await host.start();
  if (handle case PluginHostUnavailable(:final reason, :final error)) {
    logPluginHostProblem('Plugins are unavailable: $reason', error);
  }
  return handle;
});

/// Starts the plugin host in the background at launch: reads
/// [pluginHostProvider] once when it is first built (the provider itself
/// waits for the first frame and the library database) and keeps it
/// listened while mounted. Shows [child] unchanged; never rebuilds it.
class PluginHostStarter extends ConsumerStatefulWidget {
  const PluginHostStarter({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<PluginHostStarter> createState() => _PluginHostStarterState();
}

class _PluginHostStarterState extends ConsumerState<PluginHostStarter> {
  ProviderSubscription<AsyncValue<PluginHostHandle>>? _host;

  @override
  void initState() {
    super.initState();
    _host = ref.listenManual(pluginHostProvider, (_, _) {});
  }

  @override
  void dispose() {
    _host?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
