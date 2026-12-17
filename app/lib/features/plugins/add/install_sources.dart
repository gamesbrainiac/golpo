/// The install entry points of the Add plugin screen (task 6.7 of
/// add-plugin-runtime): a package URL, a scanned QR code and a package file.
///
/// Every source ends in the one install path, `PluginHost.install`, which
/// checks App Store-safe mode, validates the package and only then asks the
/// consent hook ([pluginConsentHookProvider]). Nothing here installs, trusts
/// or fetches on its own.
///
/// Seams still open, each a provider that tests and later tasks override:
/// * [pluginUrlSourceFactoryProvider]: the HTTPS package fetcher (5.15) is not
///   built yet, so there is no source for a URL and the screen says so;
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

/// Shown while no package fetcher is wired (task 5.15).
const String linkInstallNotReadyMessage =
    'Installing from a link is not ready in this version yet';

/// Shown when the plugin host did not start.
const String installHostUnavailableMessage =
    'Plugins could not start, so nothing can be installed';

/// What an entry point tells the user when it finishes.
final class PluginInstallResult {
  const PluginInstallResult(this.message, {this.installed = false});

  /// Plain words for the user.
  final String message;

  /// Whether a plugin was installed or updated.
  final bool installed;
}

/// Builds the install source for an HTTPS package URL (the fetcher of task
/// 5.15). Null in [pluginUrlSourceFactoryProvider] until that task lands.
typedef PluginUrlSourceFactory = InstallSource Function(Uri url);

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
  const SystemPluginPackagePicker();

  @override
  Future<File?> pick() async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: 'Choose a plugin package',
    );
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

/// The QR scanner; null while no camera package is chosen, which hides the QR
/// control. Overridden in tests with a fake.
final pluginQrScannerProvider = Provider<PluginQrScanner?>((ref) => null);

/// The URL source factory; null until the package fetcher (5.15) exists.
final pluginUrlSourceFactoryProvider = Provider<PluginUrlSourceFactory?>(
  (ref) => null,
);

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

  /// Installs the package at [text], an HTTPS URL (typed or scanned).
  Future<PluginInstallResult> installFromUrl(String text) async {
    if (!_allowed(InstallSourceKind.url)) {
      return const PluginInstallResult(linkInstallUnavailableMessage);
    }
    final uri = Uri.tryParse(text.trim());
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        !uri.hasAuthority) {
      return const PluginInstallResult(insecureLinkMessage);
    }
    final factory = urlSource;
    if (factory == null) {
      return const PluginInstallResult(linkInstallNotReadyMessage);
    }
    return _install(() => factory(uri));
  }

  /// Installs the package [file] (picked, or shared to the app).
  Future<PluginInstallResult> installFromFile(File file) async {
    if (!_allowed(InstallSourceKind.file)) {
      return const PluginInstallResult(fileInstallUnavailableMessage);
    }
    return _install(() => PackageFileSource(file));
  }

  bool _allowed(InstallSourceKind kind) =>
      !golpoStoreSafe && isInstallSourceAllowed(kind, storeSafe: storeSafe);

  Future<PluginInstallResult> _install(InstallSource Function() source) async {
    try {
      final outcome = await install(source(), consent);
      if (outcome == null) {
        return const PluginInstallResult(installHostUnavailableMessage);
      }
      return switch (outcome) {
        Installed(:final plugin) => PluginInstallResult(
          'Installed ${plugin.manifest.name}',
          installed: true,
        ),
        Updated(:final plugin) => PluginInstallResult(
          'Updated ${plugin.manifest.name}',
          installed: true,
        ),
        final InstallRefused r => PluginInstallResult(r.userMessage),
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
  );
});
