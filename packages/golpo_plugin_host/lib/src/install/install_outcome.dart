/// Typed results of the installer (task 5.4 of add-plugin-runtime). An
/// expected refusal is always one of these, never an exception.
library;

import 'package:golpo_core/golpo_core.dart';

import '../trust/trust_store.dart';
import 'install_source.dart';
import 'installed_plugins.dart';
import 'publisher_keys.dart';

/// Spec text for a package that fails integrity or signature checks
/// (plugin-management spec, "Invalid package file").
const String damagedPackageMessage =
    'This plugin is damaged or has been tampered with';

/// Spec text for a same-id install refused by the pin (spec, "Unsigned
/// package with the id of a signed plugin").
const String differentPublisherInstalledMessage =
    'This plugin is already installed from a different publisher';

/// Spec text for a package signed by another key than the pinned one (spec,
/// "Different key for an installed id").
const String differentPublisherUpdateMessage =
    'This update is from a different publisher';

/// Spec text for a file install in App Store-safe mode.
const String fileInstallUnavailableMessage =
    "Installing plugins from files isn't available in this version";

/// Spec text for a link install in App Store-safe mode.
const String linkInstallUnavailableMessage =
    "Installing plugins from links isn't available in this version";

/// The stages of an install, in order. `onStage` observers see each one
/// before it runs.
enum InstallStage {
  /// Reading the source into a fresh staging directory.
  staging,

  /// Archive layout, manifest, hashes, signature, API version and policy.
  validating,

  /// Trust classification and the key pin.
  trust,

  /// Waiting for the consent hook.
  consent,

  /// About to commit (the last point at which cancellation is honoured).
  committing,

  /// Commit: `plugins/<id>/` exists, the files are not moved yet.
  targetPrepared,

  /// Commit: the files are at `plugins/<id>/<version>/`, nothing recorded.
  filesMoved,

  /// Commit: the row and the pin are written (the install is done).
  recorded,
}

/// What an install did.
sealed class InstallOutcome {
  const InstallOutcome();
}

/// The plugin is installed: files committed, row and pin written.
final class Installed extends InstallOutcome {
  const Installed(this.plugin);

  final InstalledPlugin plugin;

  @override
  String toString() => 'Installed($plugin)';
}

/// The install was refused; nothing was kept.
sealed class InstallRefused extends InstallOutcome {
  const InstallRefused();

  /// Plain-language reason for the user.
  String get userMessage;
}

/// App Store-safe mode allows only bundled packages; the source was not
/// read and nothing was staged.
final class SourceNotAllowed extends InstallRefused {
  const SourceNotAllowed(this.kind);

  final InstallSourceKind kind;

  @override
  String get userMessage => switch (kind) {
    InstallSourceKind.file => fileInstallUnavailableMessage,
    _ => linkInstallUnavailableMessage,
  };

  @override
  String toString() => 'SourceNotAllowed(${kind.wireName})';
}

/// The package failed layout, manifest, hash or signature validation.
final class PackageInvalid extends InstallRefused {
  PackageInvalid(List<PackageError> errors)
    : errors = List.unmodifiable(errors);

  /// Every reason, the first being the one that stopped validation.
  final List<PackageError> errors;

  /// The reason that stopped validation.
  PackageError get error => errors.first;

  @override
  String get userMessage => switch (error.code) {
    // The spec's "Invalid package file" text; a bad signature keeps its own
    // message ("could not be verified", spec "Error message is
    // user-presentable").
    PackageErrorCode.packageHashMismatch => damagedPackageMessage,
    _ => error.code.userMessage,
  };

  @override
  String toString() => 'PackageInvalid(${error.codeName})';
}

/// The package's `apiVersion` is not supported: `package.api-too-new` (the
/// app must be updated) or `package.api-unsupported` (the plugin must be).
final class ApiIncompatibleRefused extends InstallRefused {
  const ApiIncompatibleRefused(this.error);

  final PackageError error;

  @override
  String get userMessage => error.code.userMessage;

  @override
  String toString() => 'ApiIncompatibleRefused(${error.codeName})';
}

/// The trust level is not allowed here (App Store-safe mode allows only
/// first-party packages).
final class TrustNotAllowed extends InstallRefused {
  const TrustNotAllowed(this.trust);

  final TrustLevel trust;

  @override
  String get userMessage =>
      'Only the built-in Golpo plugins can be installed in this version.';

  @override
  String toString() => 'TrustNotAllowed(${trust.name})';
}

/// The package's bundle is on the revocation list.
final class PackageRevoked extends InstallRefused {
  const PackageRevoked(this.bundleSha256);

  final String bundleSha256;

  @override
  String get userMessage =>
      'This plugin has been withdrawn because it is unsafe.';

  @override
  String toString() => 'PackageRevoked($bundleSha256)';
}

/// The key pin refuses the package ([RevokedPublisher],
/// [DifferentPublisher] or [UnsignedReplacingSigned]); the installed plugin
/// and its data, if any, are unchanged.
final class PublisherRefused extends InstallRefused {
  const PublisherRefused(this.decision);

  final PinRefused decision;

  @override
  String get userMessage => switch (decision) {
    UnsignedReplacingSigned() => differentPublisherInstalledMessage,
    DifferentPublisher() => differentPublisherUpdateMessage,
    RevokedPublisher() =>
      'This plugin has been withdrawn because its publisher key is unsafe.',
  };

  @override
  String toString() => 'PublisherRefused(${decision.runtimeType})';
}

/// The manifest's id or version cannot be used as a directory name.
final class UnsafeInstallPath extends InstallRefused {
  const UnsafeInstallPath(this.field, this.problem);

  /// `id` or `version`.
  final String field;

  /// Fixed text.
  final String problem;

  @override
  String get userMessage => PackageErrorCode.manifestInvalidField.userMessage;

  @override
  String toString() => 'UnsafeInstallPath($field: $problem)';
}

/// `plugins/` already holds a different id equal ignoring case; on a
/// case-insensitive file system both would share one directory.
final class InstallPathCollision extends InstallRefused {
  const InstallPathCollision(this.existingName);

  final String existingName;

  @override
  String get userMessage =>
      'This plugin cannot be installed next to an installed plugin with a '
      'similar name.';

  @override
  String toString() => 'InstallPathCollision($existingName)';
}

/// The id is already installed: the package must go through the update
/// path (task 5.6; spec, "Installing a plugin id that is already
/// installed"). Returned when no update handler is configured. Nothing was
/// changed and the staged package was discarded.
final class AlreadyInstalled extends InstallRefused {
  const AlreadyInstalled({
    required this.installed,
    required this.decision,
    required this.packageVersion,
  });

  /// The installed plugin.
  final InstalledPlugin installed;

  /// The pin decision for the offered package (accepted: refusals are
  /// [PublisherRefused]).
  final PinAccepted decision;

  /// The offered package's version.
  final SemanticVersion packageVersion;

  @override
  String get userMessage => 'This plugin is already installed.';

  @override
  String toString() => 'AlreadyInstalled(${installed.pluginId})';
}

/// Another install of the same id committed first. Nothing of this install
/// was kept.
final class InstallConflict extends InstallRefused {
  const InstallConflict(this.pluginId);

  final String pluginId;

  @override
  String get userMessage => 'This plugin was installed in the meantime.';

  @override
  String toString() => 'InstallConflict($pluginId)';
}

/// Why an install was cancelled.
enum InstallCancelReason {
  /// The consent hook answered decline.
  declined,

  /// The consent hook threw.
  consentFailed,

  /// The consent hook did not answer in time.
  timedOut,

  /// The caller cancelled through [InstallCancellation].
  cancelled,
}

/// The install was cancelled; nothing was kept.
final class InstallCancelled extends InstallOutcome {
  const InstallCancelled(this.reason, this.stage);

  final InstallCancelReason reason;

  /// The stage the install had reached.
  final InstallStage stage;

  @override
  String toString() => 'InstallCancelled(${reason.name} at ${stage.name})';
}

/// Why an install failed for a reason other than the package.
enum InstallFailure {
  /// A file-system operation failed (disk full, permissions, a rename across
  /// volumes).
  storage,

  /// The committed files did not match the verified package.
  filesChanged,

  /// A stored pin or install record is invalid (fail closed).
  corruptRecord,
}

/// The install failed; nothing was kept.
final class InstallFailed extends InstallOutcome {
  const InstallFailed(this.failure, this.stage);

  final InstallFailure failure;

  final InstallStage stage;

  @override
  String toString() => 'InstallFailed(${failure.name} at ${stage.name})';
}
