/// Which install sources App Store-safe mode allows (task 5.10 of
/// add-plugin-runtime; design D10, D14, D15).
///
/// Safe mode allows the bundled first-party plugins and nothing else. The
/// decision is one exhaustive switch over [InstallSourceKind], so a source
/// kind added later does not compile until someone decides, here, whether
/// the store flavour may use it. The installer calls this before it opens
/// the source or stages anything, and the app's install screens call it to
/// hide entry points.
///
/// Seams owned by later tasks, each of which must start with
/// `if (golpoStoreSafe) return <refused or nothing>;` (so the rest compiles
/// out of store builds) or call [isInstallSourceAllowed]:
/// - 5.5 bundled install and "Restore built-in plugins": the only allowed
///   kind; removal of bundled plugins stays allowed.
/// - 5.6 update path and the 24-hour update checks: only kinds that
///   [InstallSourceKind.checksForUpdates] ever contact a network; the bundled
///   kind never does.
/// - 5.14 to 5.16 package fetcher, URL and repository sources and 5.22 to
///   5.25 unpacked manifest-link adapter: no request is made in safe mode.
/// - 6.6, 6.7, 6.15 screens and share-to-app / deep-link handlers: hidden or
///   declined through this function and [golpoStoreSafe].
library;

import '../policy.dart';
import 'install_source.dart';

/// Whether a package from a [kind] source may be installed. [storeSafe]
/// null means the build's own setting; it can only tighten ([resolveStoreSafe]).
bool isInstallSourceAllowed(InstallSourceKind kind, {bool? storeSafe}) {
  if (!resolveStoreSafe(storeSafe)) return true;
  return switch (kind) {
    InstallSourceKind.bundled => true,
    InstallSourceKind.repo => false,
    InstallSourceKind.url => false,
    InstallSourceKind.file => false,
  };
}
