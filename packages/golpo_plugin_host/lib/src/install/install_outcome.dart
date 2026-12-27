/// Typed results of the installer (task 5.4 of add-plugin-runtime). An
/// expected refusal is always one of these, never an exception.
library;

import 'package:golpo_core/golpo_core.dart';

import '../trust/trust_store.dart';
import 'install_source.dart';
import 'installed_plugins.dart';
import 'package_fetch.dart';
import 'permission_diff.dart';
import 'publisher_keys.dart';
import 'repo_resolver.dart';

/// Spec text for a package that fails integrity or signature checks
/// (plugin-management spec, "Invalid package file").
const String damagedPackageMessage =
    'This plugin is damaged or has been tampered with';

/// Spec text for a manifest link whose bundle is not beside the manifest
/// (plugin-management spec, "Bundle missing").
const String bundleMissingMessage =
    'The plugin file named in this manifest was not found next to it';

/// Spec text for a manifest that names a bundle on another host
/// (plugin-management spec, "Bundle on another host").
const String bundleOtherHostMessage =
    'The plugin file must be hosted next to its manifest';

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

/// Spec text for a package that uses the id of a bundled plugin and is not
/// signed by the first-party key (plugin-management spec, "Stranger's package
/// with a Golpo plugin id").
const String reservedPluginIdMessage =
    'This plugin uses the id of a Golpo plugin, but it was not made by Golpo';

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

/// The package could not be downloaded from its link (task 5.15): an
/// insecure or private address, a redirect that could not be followed, no
/// package at the link or the host unreachable. Nothing was staged. A body
/// past the size limit is [PackageInvalid] with `package.too-large`
/// instead, like an oversized file.
final class PackageDownloadRefused extends InstallRefused {
  const PackageDownloadRefused(this.failure);

  final PackageFetchFailure failure;

  @override
  String get userMessage => failure.userMessage;

  @override
  String toString() => 'PackageDownloadRefused(${failure.name})';
}

/// The repository lookup of a repository address gave no package (task
/// 5.16): the latest release has none, or the lookup is unavailable (the
/// user is offered Retry then). Nothing was staged.
final class RepositoryLookupRefused extends InstallRefused {
  const RepositoryLookupRefused(this.failure);

  final RepositoryLookupFailure failure;

  /// Whether Retry is offered.
  bool get canRetry => failure.canRetry;

  @override
  String get userMessage => failure.userMessage;

  @override
  String toString() => 'RepositoryLookupRefused(${failure.name})';
}

/// The package failed layout, manifest, hash or signature validation.
final class PackageInvalid extends InstallRefused {
  PackageInvalid(List<PackageError> errors, {this.unpacked = false})
    : errors = List.unmodifiable(errors);

  /// Whether the package came in its unpacked form (a manifest link), whose
  /// bundle problems have their own wording.
  final bool unpacked;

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
    PackageErrorCode.packageBundleMissing when unpacked => bundleMissingMessage,
    PackageErrorCode.packageBundleOtherHost when unpacked =>
      bundleOtherHostMessage,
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

/// The package's bundle, or its plugin id and version, is on the revocation
/// list ([bundleSha256] is the offered bundle's hash either way).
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

/// The package's id belongs to a plugin of the app's bundled index and the
/// first-party key did not sign the package. Refused from every source,
/// before consent; nothing was changed.
final class ReservedPluginId extends InstallRefused {
  const ReservedPluginId(this.pluginId);

  final String pluginId;

  @override
  String get userMessage => reservedPluginIdMessage;

  @override
  String toString() => 'ReservedPluginId($pluginId)';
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

/// A removal of the id began and did not finish (its tombstone exists, task
/// 5.9): what the removed plugin stored may not all be wiped yet, so the id
/// is neither installed afresh (it would inherit that data, design D9) nor
/// updated (task 5.30). The pending removal is completed at the next start
/// (`PluginRemover.finishPendingRemovals`). Nothing was changed.
final class RemovalPending extends InstallRefused {
  const RemovalPending(this.pluginId);

  final String pluginId;

  @override
  String get userMessage => removalPendingMessage;

  @override
  String toString() => 'RemovalPending($pluginId)';
}

/// Text of [RemovalPending].
const String removalPendingMessage =
    'This plugin is still being removed. Restart Golpo and try again.';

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

  /// The ids reserved for first-party plugins could not be read, so a package
  /// that is not first-party cannot be checked against them (fail closed).
  reservedIdsUnreadable,

  /// Secrets an earlier installation left under the plugin's id could not be
  /// deleted (a locked keychain), so the new plugin could have read them.
  leftoverSecrets,
}

/// The install failed; nothing was kept.
final class InstallFailed extends InstallOutcome {
  const InstallFailed(this.failure, this.stage);

  final InstallFailure failure;

  final InstallStage stage;

  @override
  String toString() => 'InstallFailed(${failure.name} at ${stage.name})';
}

/// Spec text for an unsigned release of a signed plugin found by an update
/// check (spec, "Unsigned release of a signed plugin").
const String unsignedUpdateMessage =
    "This update is not signed by the plugin's publisher";

/// An installed plugin was updated (task 5.6): the new version's files,
/// row and pin are committed and [plugin] is what runs from now on.
final class Updated extends InstallOutcome {
  Updated({
    required this.previous,
    required this.plugin,
    required this.diff,
    required this.consentAsked,
    required List<String> failedHooks,
    required this.previousFilesRemoved,
  }) : failedHooks = List.unmodifiable(failedHooks);

  /// The record that was replaced.
  final InstalledPlugin previous;

  /// The record now installed.
  final InstalledPlugin plugin;

  /// What changed in permissions, trust and signer.
  final PermissionDiff diff;

  /// Whether the consent hook was asked (and accepted).
  final bool consentAsked;

  /// Names of the after-commit hooks that threw (the update is committed
  /// regardless; see `PluginUpdateHook`).
  final List<String> failedHooks;

  /// Whether the previous version's directory was deleted (otherwise the
  /// next `recover()` deletes it).
  final bool previousFilesRemoved;

  @override
  String toString() =>
      'Updated(${plugin.pluginId} ${previous.version} -> ${plugin.version})';
}

/// Why the update path refused a package (task 5.6).
enum UpdateRefusal {
  /// The package's version is lower than the installed one.
  downgrade,

  /// The package's version has the same precedence as the installed one
  /// (whatever its build metadata or content).
  sameVersion,

  /// The version differs from the installed one only in letter case, so
  /// both would share one directory on a case-insensitive file system.
  versionCollision,

  /// An update check offered an unsigned package for a signed plugin.
  unsignedRelease,

  /// Signed by another key, without a valid rotation.
  differentPublisher,

  /// The signer, or the pinned key, is revoked.
  revokedPublisher,

  /// An update of one plugin delivered a package with another id.
  otherPlugin,

  /// An update was asked for a plugin that is not installed.
  notInstalled,
}

/// The update path refused the package; the installed plugin, its files
/// and its data are unchanged and it keeps running.
final class UpdateRefused extends InstallRefused {
  const UpdateRefused(
    this.reason, {
    required this.pluginId,
    this.installedVersion,
    this.packageVersion,
    this.pin,
  });

  final UpdateRefusal reason;

  /// The plugin the update was for.
  final String pluginId;

  /// The installed version; null when not installed.
  final String? installedVersion;

  /// The offered package's version; null when not read.
  final String? packageVersion;

  /// The pin decision, for the publisher refusals.
  final PinRefused? pin;

  @override
  String get userMessage => switch (reason) {
    UpdateRefusal.downgrade =>
      'This update is older than the installed version',
    UpdateRefusal.sameVersion =>
      'This version of the plugin is already installed',
    UpdateRefusal.versionCollision =>
      PackageErrorCode.manifestInvalidField.userMessage,
    UpdateRefusal.unsignedRelease => unsignedUpdateMessage,
    UpdateRefusal.differentPublisher => differentPublisherUpdateMessage,
    UpdateRefusal.revokedPublisher =>
      'This plugin has been withdrawn because its publisher key is unsafe.',
    UpdateRefusal.otherPlugin => 'This update is for a different plugin',
    UpdateRefusal.notInstalled => 'This plugin is not installed',
  };

  @override
  String toString() =>
      'UpdateRefused(${reason.name}: $pluginId $installedVersion -> '
      '$packageVersion)';
}
