/// The install entry points of the Add plugin screen (task 6.7 of
/// add-plugin-runtime): a package URL, a scanned QR code and a package file.
///
/// Every source ends in the one install path, `PluginHost.install`, which
/// checks App Store-safe mode, validates the package and only then asks the
/// consent hook ([pluginConsentHookProvider]). Nothing here installs, trusts
/// or fetches on its own.
///
/// Seams still open, each a provider that tests and later tasks override:
/// * [pluginUrlSourceFactoryProvider]: the HTTPS package fetcher (5.15),
///   which follows redirects under the host's HTTPS, address and size rules;
///   null in store builds, where link installs are compiled out;
/// * [pluginConsentHookProvider]: the consent sheet (task 6.8); nothing is
///   installed without the user seeing what the plugin can access and tapping
///   Install;
/// * [pluginQrScannerProvider]: no camera package is chosen yet (owner
///   decision), so the QR control is not shown.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/plugins/add/consent_sheet.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_providers.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// Spec text for a link that is not HTTPS.
const String insecureLinkMessage =
    'Plugins can only be downloaded over a secure connection';

/// Spec text for a file install in App Store-safe mode.
const String fileInstallUnavailableMessage =
    "Installing plugins from files isn't available in this version";

/// Spec text for a link install in App Store-safe mode.
const String linkInstallUnavailableMessage =
    "Installing plugins from links isn't available in this version";

/// Shown when no package fetcher is wired (a test without one).
const String linkInstallNotReadyMessage =
    'Installing from a link is not ready in this version yet';

/// Shown when the plugin host did not start.
const String installHostUnavailableMessage =
    'Plugins could not start, so nothing can be installed';

/// What an entry point tells the user when it finishes.
final class PluginInstallResult {
  const PluginInstallResult(
    this.message, {
    this.installed = false,
    this.semanticsLabel,
    this.canRetry = false,
    this.retryLabel = 'Try again',
    this.release,
  });

  /// Plain words for the user.
  final String message;

  /// Whether a plugin was installed or updated.
  final bool installed;

  /// What a screen reader says for [message], when it needs more than the
  /// words (the repository states below).
  final String? semanticsLabel;

  /// Whether the user is offered "Try again" (a repository lookup that could
  /// not be made right now).
  final bool canRetry;

  /// The words on the retry button.
  final String retryLabel;

  /// The release whose packages the user chooses from, when it has several.
  final RepositoryRelease? release;
}

/// Looks up the latest release of a repository (task 6.13; the host's
/// [RepositoryResolver]) and builds the source of one of its packages.
abstract interface class PluginRepositoryLookup {
  Future<RepositoryRelease> latestRelease(RepositoryAddress address);

  InstallSource source(RepositoryRelease release, ReleaseAsset asset);
}

/// The host's resolver and package fetcher.
final class HostRepositoryLookup implements PluginRepositoryLookup {
  HostRepositoryLookup();

  final _resolver = RepositoryResolver();
  final _fetcher = PackageFetcher();

  @override
  Future<RepositoryRelease> latestRelease(RepositoryAddress address) =>
      _resolver.latestRelease(address);

  @override
  InstallSource source(RepositoryRelease release, ReleaseAsset asset) =>
      release.source(asset, _fetcher);
}

/// Shown when no repository lookup is wired (a test without one).
const String repositoryInstallNotReadyMessage =
    'Installing from a repository is not ready in this version yet';

/// Screen reader labels of the repository states.
const String repositoryNotFoundLabel = 'No plugin found in this repository';
const String repositoryUnavailableLabel = 'Repository could not be checked';
const String manifestInstallFailedLabel = 'Manifest install failed';
const String notARepositoryLabel = 'This link is not a plugin or repository';

/// Builds the install source for an HTTPS package URL (the fetcher of task
/// 5.15).
typedef PluginUrlSourceFactory = InstallSource Function(Uri url);

/// Builds the install source for an HTTPS link to a `manifest.json` (the
/// manifest-link source of task 5.23): the bundle is fetched from beside it.
typedef PluginManifestSourceFactory = InstallSource Function(Uri url);

/// Builds the install source for a shared `manifest.json` file and the bundle
/// file picked for it (the manifest-file source of task 5.25).
typedef PluginManifestFileSourceFactory = InstallSource Function(
  File manifest,
  File bundle,
);

/// Shown on the retry button of a manifest install.
const String manifestRetryLabel = 'Retry';

/// Shown when a manifest file is handed over but no source is wired.
const String manifestFileNotReadyMessage =
    'Installing from a manifest file is not ready in this version yet';

/// Whether [file] is a plugin manifest (a `.json` file) rather than a
/// `.golpo` package. Only the name is looked at; the installer checks the
/// content.
bool isManifestFile(File file) {
  final name = file.uri.pathSegments.isEmpty ? '' : file.uri.pathSegments.last;
  return name.toLowerCase().endsWith('.json');
}

/// Scans a QR code that holds a package URL. Null when the user backed out.
abstract interface class PluginQrScanner {
  Future<String?> scan();
}

/// Picks a plugin package file.
abstract interface class PluginPackagePicker {
  /// The chosen file, or null when the user backed out. The caller deletes
  /// it with [discard] when the install is over.
  Future<File?> pick();

  /// Removes a staged copy made by [pick].
  Future<void> discard(File file);
}

/// The system file picker. Any file type is offered: a `.golpo` extension
/// filter would hide packages on devices whose type tables do not know it;
/// the installer checks the content.
final class SystemPluginPackagePicker implements PluginPackagePicker {
  const SystemPluginPackagePicker({
    this.dialogTitle = 'Choose a plugin package',
  });

  /// The title of the system picker.
  final String dialogTitle;

  @override
  Future<File?> pick() async {
    final picked = await FilePicker.pickFiles(dialogTitle: dialogTitle);
    for (final file in picked) {
      final path = file.path;
      if (path != null) return File(path);
    }
    return null;
  }

  @override
  Future<void> discard(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Best effort: the picker's cache is swept by the system.
    }
  }
}

/// The package picker; overridden in tests.
final pluginPackagePickerProvider = Provider<PluginPackagePicker>(
  (ref) => const SystemPluginPackagePicker(),
);

/// The picker for the bundle file named by a shared `manifest.json`; the
/// same system picker with its own title. Overridden in tests.
final pluginBundlePickerProvider = Provider<PluginPackagePicker>(
  (ref) => const SystemPluginPackagePicker(
    dialogTitle: 'Choose the plugin file named in the manifest',
  ),
);

/// The QR scanner; null while no camera package is chosen, which hides the QR
/// control. Overridden in tests with a fake.
final pluginQrScannerProvider = Provider<PluginQrScanner?>((ref) => null);

/// The URL source factory: the host's package fetcher (task 5.15), or null in
/// a store build (link installs are refused before this is used, and the
/// constant condition lets the compiler drop the fetcher there).
final pluginUrlSourceFactoryProvider = Provider<PluginUrlSourceFactory?>(
  (ref) => golpoStoreSafe ? null : _fetchedUrlSource,
);

/// The repository lookup, or null in a store build (repository installs are
/// refused before this is used, and the constant condition lets the compiler
/// drop the resolver there).
final pluginRepositoryLookupProvider = Provider<PluginRepositoryLookup?>(
  (ref) => golpoStoreSafe ? null : HostRepositoryLookup(),
);

/// The manifest-link source factory, or null in a store build (manifest
/// installs are refused before this is used, and the constant condition lets
/// the compiler drop the source there).
final pluginManifestSourceFactoryProvider =
    Provider<PluginManifestSourceFactory?>(
      (ref) => golpoStoreSafe ? null : _manifestLinkSource,
    );

/// The manifest-file source factory, or null in a store build (the constant
/// condition lets the compiler drop the source there).
final pluginManifestFileSourceFactoryProvider =
    Provider<PluginManifestFileSourceFactory?>(
      (ref) => golpoStoreSafe ? null : _manifestFileSource,
    );

InstallSource _manifestFileSource(File manifest, File bundle) =>
    ManifestFileSource.files(manifest: manifest, bundle: bundle);

InstallSource _manifestLinkSource(Uri url) =>
    ManifestLinkSource(url.toString(), fetcher: PackageFetcher());

InstallSource _fetchedUrlSource(Uri url) =>
    UrlPackageSource(url.toString(), fetcher: PackageFetcher());

/// Shows the consent sheet (task 6.8) on the root navigator; nothing installs
/// unless the user taps Install on it.
final pluginConsentHookProvider = Provider<ConsentHook>(
  (ref) => ref.watch(consentSheetControllerProvider).present,
);

/// Hands sources to the host's install path.
final class PluginInstallEntry {
  PluginInstallEntry({
    required this.install,
    required this.storeSafe,
    required this.consent,
    this.urlSource,
    this.repository,
    this.manifestSource,
    this.manifestFileSource,
  });

  /// `PluginHost.install` of the started host (null result: the host could
  /// not start).
  final Future<InstallOutcome?> Function(
    InstallSource source,
    ConsentHook consent,
  )
  install;

  /// Whether App Store-safe mode is on.
  final bool storeSafe;

  final ConsentHook consent;

  final PluginUrlSourceFactory? urlSource;

  /// The manifest-link source (task 6.15); null where it is not available.
  final PluginManifestSourceFactory? manifestSource;

  /// The manifest-file source (task 6.16); null where it is not available.
  final PluginManifestFileSourceFactory? manifestFileSource;

  /// The repository lookup (task 6.13); null where it is not available.
  final PluginRepositoryLookup? repository;

  /// Installs from [text], an HTTPS package link or a GitHub repository
  /// address (typed or scanned).
  Future<PluginInstallResult> installFromUrl(String text) async {
    final address = RepositoryAddress.tryParse(text);
    if (address != null) return _installFromRepository(address);
    if (!_allowed(InstallSourceKind.url)) {
      return const PluginInstallResult(linkInstallUnavailableMessage);
    }
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority) {
      return const PluginInstallResult(insecureLinkMessage);
    }
    if (isManifestLink(uri)) {
      final manifest = manifestSource;
      if (manifest == null) {
        return const PluginInstallResult(linkInstallNotReadyMessage);
      }
      return _install(() => manifest(uri), manifest: true);
    }
    final factory = urlSource;
    if (factory == null) {
      return const PluginInstallResult(linkInstallNotReadyMessage);
    }
    return _install(() => factory(uri));
  }

  Future<PluginInstallResult> _installFromRepository(
    RepositoryAddress address,
  ) async {
    if (!_allowed(InstallSourceKind.repo)) {
      return const PluginInstallResult(linkInstallUnavailableMessage);
    }
    final lookup = repository;
    if (lookup == null) {
      return const PluginInstallResult(repositoryInstallNotReadyMessage);
    }
    final RepositoryRelease release;
    try {
      release = await lookup.latestRelease(address);
    } on RepositoryLookupException catch (e) {
      return _lookupFailure(e.failure);
    } on Object {
      return _lookupFailure(RepositoryLookupFailure.unavailable);
    }
    final only = release.onlyAsset;
    if (only == null) {
      return PluginInstallResult(
        'Release ${release.version} of ${address.name} has more than one '
        'package. Choose one to install.',
        release: release,
      );
    }
    return installFromRelease(release, only);
  }

  /// Installs [asset], one of the packages of [release] (chosen by the user
  /// when the release has several).
  Future<PluginInstallResult> installFromRelease(
    RepositoryRelease release,
    ReleaseAsset asset,
  ) async {
    final lookup = repository;
    if (!_allowed(InstallSourceKind.repo) || lookup == null) {
      return const PluginInstallResult(linkInstallUnavailableMessage);
    }
    return _install(() => lookup.source(release, asset));
  }

  PluginInstallResult _lookupFailure(RepositoryLookupFailure failure) =>
      switch (failure) {
        RepositoryLookupFailure.noPackage => PluginInstallResult(
          failure.userMessage,
          semanticsLabel: '$repositoryNotFoundLabel. ${failure.userMessage}',
        ),
        RepositoryLookupFailure.unavailable => PluginInstallResult(
          failure.userMessage,
          semanticsLabel: '$repositoryUnavailableLabel. ${failure.userMessage}',
          canRetry: true,
        ),
      };

  /// Installs the package [file] (picked, or shared to the app).
  Future<PluginInstallResult> installFromFile(File file) async {
    if (!_allowed(InstallSourceKind.file)) {
      return const PluginInstallResult(fileInstallUnavailableMessage);
    }
    return _install(() => PackageFileSource(file));
  }

  /// Installs the shared `manifest.json` [manifest] with the [bundle] file
  /// the user picked for it.
  Future<PluginInstallResult> installFromManifestFile(
    File manifest,
    File bundle,
  ) async {
    if (!_allowed(InstallSourceKind.file)) {
      return const PluginInstallResult(fileInstallUnavailableMessage);
    }
    final factory = manifestFileSource;
    if (factory == null) {
      return const PluginInstallResult(manifestFileNotReadyMessage);
    }
    if (!bundle.existsSync()) return _manifestFailure(bundleMissingMessage);
    return _install(() => factory(manifest, bundle), manifest: true);
  }

  bool _allowed(InstallSourceKind kind) => !golpoStoreSafe && !storeSafe;

  Future<PluginInstallResult> _install(
    InstallSource Function() source, {
    bool manifest = false,
  }) async {
    try {
      final outcome = await install(source(), consent);
      if (outcome == null) {
        return const PluginInstallResult(installHostUnavailableMessage);
      }
      final kinds = linkKindsExplanation(outcome);
      if (kinds != null) {
        return PluginInstallResult(
          kinds,
          semanticsLabel: '$notARepositoryLabel. $kinds',
        );
      }
      return switch (outcome) {
        RepositoryLookupRefused(:final failure) => _lookupFailure(failure),
        Installed(:final plugin) => PluginInstallResult(
          'Installed ${plugin.manifest.name}',
          installed: true,
        ),
        Updated(:final plugin) => PluginInstallResult(
          'Updated ${plugin.manifest.name}',
          installed: true,
        ),
        PackageDownloadRefused(:final failure)
            when manifest && failure == PackageFetchFailure.unavailable =>
          _manifestFailure(failure.userMessage, canRetry: true),
        final InstallRefused r when manifest => _manifestFailure(
          r.userMessage,
          canRetry: r.userMessage == bundleMissingMessage,
        ),
        final InstallRefused r => PluginInstallResult(
          r.userMessage,
          semanticsLabel: _manifestLabel(r.userMessage),
        ),
        InstallCancelled() => const PluginInstallResult(
          'The install was cancelled and nothing was changed',
        ),
        InstallFailed() => const PluginInstallResult(
          'The plugin could not be installed. Nothing was changed.',
        ),
      };
    } on Object {
      return const PluginInstallResult(
        'The plugin could not be installed. Nothing was changed.',
      );
    }
  }
}

/// A failed manifest install: the plain [message], a screen reader label that
/// says what failed first, and Retry where trying again can help (the bundle
/// was not found, or the network was down). A bundle that does not match the
/// manifest and a bundle on another host offer no way to install it.
PluginInstallResult _manifestFailure(String message, {bool canRetry = true}) =>
    PluginInstallResult(
      message,
      semanticsLabel: '$manifestInstallFailedLabel. $message',
      canRetry: canRetry,
      retryLabel: manifestRetryLabel,
    );

/// Screen reader label of the two manifest messages (plugin-management spec,
/// "Bundle missing", "Bundle on another host"); null for any other message.
String? _manifestLabel(String message) =>
    message == bundleMissingMessage || message == bundleOtherHostMessage
    ? '$manifestInstallFailedLabel. $message'
    : null;

/// The entry points over the app's plugin host. Overridden in tests.
final pluginInstallEntryProvider = Provider<PluginInstallEntry>((ref) {
  return PluginInstallEntry(
    install: (source, consent) async {
      final handle = await ref.read(pluginHostProvider.future);
      if (handle is! PluginHostReady) return null;
      return handle.host.install(source, consent: consent);
    },
    storeSafe: ref.watch(pluginStoreSafeProvider),
    consent: ref.watch(pluginConsentHookProvider),
    urlSource: ref.watch(pluginUrlSourceFactoryProvider),
    repository: ref.watch(pluginRepositoryLookupProvider),
    manifestSource: ref.watch(pluginManifestSourceFactoryProvider),
    manifestFileSource: ref.watch(pluginManifestFileSourceFactoryProvider),
  );
});
