/// What the install consent screen shows, and its answer (task 5.4 of
/// add-plugin-runtime; plugin-management spec, "Pre-install consent
/// summary", "Trust levels", "Update source disclosed"; threat T13).
///
/// A [ConsentRequest] is built only from a package that passed every check
/// (layout, manifest, hashes, signature, API version, policy, pin). It is
/// immutable. Plugin-controlled text (name, description, author) is
/// stripped of control, bidirectional-formatting and zero-width characters
/// and cut to the manifest limits, so the screen (group 6) can render it as
/// plain text as is. Domain lists are never cut: the user must see every
/// domain the plugin may contact.
library;

import 'package:golpo_core/golpo_core.dart';

import 'install_source.dart';
import 'permission_diff.dart';
import 'publisher_keys.dart';
import 'repo_resolver.dart';

/// The consent hook's answer. Only [accept] lets an install continue.
enum ConsentDecision { accept, decline }

/// Shows the consent screen for [request] and completes with the user's
/// answer. Throwing, not answering within the installer's timeout, or the
/// install being cancelled all count as cancel.
typedef ConsentHook = Future<ConsentDecision> Function(ConsentRequest request);

/// Everything the consent screen shows for one install.
final class ConsentRequest {
  ConsentRequest._({
    required this.pluginId,
    required this.name,
    required this.version,
    required this.description,
    required this.authorName,
    required this.apiVersion,
    required this.trust,
    required this.signerKeyId,
    required this.signerFingerprint,
    required List<PluginCapability> capabilities,
    required List<String> networkDomains,
    required List<String> signInDomains,
    required this.usesSecureStorage,
    required this.settingsCount,
    required List<String> secretSettingLabels,
    required this.sourceKind,
    required this.sourceOrigin,
    this.sourceRelease,
    this.update,
  }) : capabilities = List.unmodifiable(capabilities),
       networkDomains = List.unmodifiable(networkDomains),
       signInDomains = List.unmodifiable(signInDomains),
       secretSettingLabels = List.unmodifiable(secretSettingLabels);

  /// The request for a verified [manifest] of trust [trust], signed by
  /// [signer] (null: unsigned), from [source].
  factory ConsentRequest.of({
    required PluginManifest manifest,
    required TrustLevel trust,
    required PublisherKey? signer,
    required InstallSource source,
  }) => ConsentRequest._(
    pluginId: manifest.id,
    name: boundedDisplayText(manifest.name, ManifestLimits.nameMaxLength),
    version: manifest.version.toString(),
    description: boundedDisplayText(
      manifest.description,
      ManifestLimits.descriptionMaxLength,
    ),
    authorName: boundedDisplayText(
      manifest.author.name,
      ManifestLimits.authorNameMaxLength,
    ),
    apiVersion: manifest.apiVersion.toString(),
    trust: trust,
    signerKeyId: signer?.keyId,
    signerFingerprint: signer == null
        ? null
        : displayFingerprint(signer.fingerprint),
    capabilities: manifest.capabilities,
    networkDomains: manifest.permissions.network,
    signInDomains: manifest.permissions.signInDomains,
    usesSecureStorage: manifest.permissions.secureStorage,
    settingsCount: manifest.settings.length,
    secretSettingLabels: [
      for (final s in manifest.settings)
        if (s.type == SettingType.secret)
          boundedDisplayText(s.label, ManifestLimits.settingLabelMaxLength),
    ],
    sourceKind: source.kind,
    sourceOrigin: source.origin,
    sourceRelease: source is RepositoryPackageSource
        ? source.release.version
        : null,
  );

  /// The request for an update of an installed plugin to the verified
  /// [manifest] (task 5.6): everything [ConsentRequest.of] shows, plus
  /// [update] with the installed version and the permission changes.
  factory ConsentRequest.forUpdate({
    required PluginManifest manifest,
    required TrustLevel trust,
    required PublisherKey? signer,
    required InstallSource source,
    required UpdateConsentDetails update,
  }) {
    final base = ConsentRequest.of(
      manifest: manifest,
      trust: trust,
      signer: signer,
      source: source,
    );
    return ConsentRequest._(
      pluginId: base.pluginId,
      name: base.name,
      version: base.version,
      description: base.description,
      authorName: base.authorName,
      apiVersion: base.apiVersion,
      trust: base.trust,
      signerKeyId: base.signerKeyId,
      signerFingerprint: base.signerFingerprint,
      capabilities: base.capabilities,
      networkDomains: base.networkDomains,
      signInDomains: base.signInDomains,
      usesSecureStorage: base.usesSecureStorage,
      settingsCount: base.settingsCount,
      secretSettingLabels: base.secretSettingLabels,
      sourceKind: base.sourceKind,
      sourceOrigin: base.sourceOrigin,
      sourceRelease: base.sourceRelease,
      update: update,
    );
  }

  /// Whether the plugin may contact any website once this is accepted: it
  /// declares so, or the user allowed it and that choice stays.
  bool get reachesAnyWebsite =>
      networkDomains.contains(anyHostPermission) ||
      update?.anyWebsite == AnyWebsiteAfterUpdate.stays;

  /// Set when this is the consent for an update of an installed plugin
  /// (task 5.6); null for a new install.
  final UpdateConsentDetails? update;

  /// The verified manifest id (reverse DNS, ASCII).
  final String pluginId;

  /// Display name, bounded.
  final String name;

  /// The version as written in the manifest.
  final String version;

  /// Description, bounded.
  final String description;

  /// The publisher as the manifest names it, bounded. Only [trust] says
  /// whether Golpo vouches for it.
  final String authorName;

  /// The plugin API version the plugin targets (`major.minor`).
  final String apiVersion;

  /// First-party ("Golpo" badge) or unverified (the warning).
  final TrustLevel trust;

  /// The key that signed the package; null when unsigned.
  final String? signerKeyId;

  /// The signer's fingerprint for display (SHA-256 of the public key, hex in
  /// groups of four); null when unsigned.
  final String? signerFingerprint;

  /// Declared capabilities, in manifest order.
  final List<PluginCapability> capabilities;

  /// Every network domain pattern, in manifest order.
  final List<String> networkDomains;

  /// Every sign-in domain (normalised host names).
  final List<String> signInDomains;

  /// Whether the plugin stores secrets in secure storage.
  final bool usesSecureStorage;

  /// How many settings the plugin declares.
  final int settingsCount;

  /// The labels of the plugin's `secret` settings, in manifest order (labels
  /// only: a secret's value is never part of a consent request).
  final List<String> secretSettingLabels;

  /// Where the package came from.
  final InstallSourceKind sourceKind;

  /// The source's address (file name, URL, repository), bounded.
  final String sourceOrigin;

  /// The release version (tag without a leading `v`) when the package comes
  /// from a repository release, shown with the repository; else null.
  final String? sourceRelease;

  /// Spec text of the danger-coloured warning an unverified plugin's
  /// consent screen shows (spec, "Unverified warning"); it goes with
  /// [requiresRiskAcknowledgement] and no build flavour can turn it off.
  static const unverifiedWarning =
      'Unverified plugin — Golpo cannot confirm who made this';

  /// Whether the plugin is unverified (unsigned or not first-party).
  bool get isUnverified => trust == TrustLevel.unverified;

  /// Whether Install stays disabled until "I understand the risk" is ticked
  /// (spec, "Unverified warning").
  bool get requiresRiskAcknowledgement => isUnverified;

  /// Whether the strong account warning is shown (spec, "Unverified account
  /// plugin gets a strong warning").
  bool get showsAccountWarning =>
      isUnverified && capabilities.contains(PluginCapability.account);

  /// Whether the screen states that Golpo will contact [sourceOrigin] to
  /// look for updates (spec, "Update source disclosed").
  bool get disclosesUpdateChecks => sourceKind.checksForUpdates;

  @override
  String toString() => 'ConsentRequest($pluginId $version, ${trust.name})';
}

/// What an update does to the user's choice of any website for the plugin
/// (allow-any-host design D12).
enum AnyWebsiteAfterUpdate {
  /// The user made no such choice, or it means nothing for the new version.
  notChosen,

  /// The same key signed the new version, so it may still contact any website.
  stays,

  /// The new version has another key or none: the user has to allow it again.
  ends,
}

/// What an update's consent screen adds to a [ConsentRequest] (task 5.6;
/// plugin-management spec, "Updates with permission re-consent", "Same key
/// for an installed id", "Unsigned plugin update").
final class UpdateConsentDetails {
  const UpdateConsentDetails({
    required this.installedVersion,
    required this.diff,
    required this.fullConsent,
    this.anyWebsite = AnyWebsiteAfterUpdate.notChosen,
  });

  /// The version installed now (from the install record).
  final String installedVersion;

  /// What the update adds and removes.
  final PermissionDiff diff;

  /// Whether the full consent screen is shown, as for a new install, with
  /// [sameAuthorWarning] (the installed plugin or the update is unsigned,
  /// so Golpo cannot tie the update to the installed plugin's author).
  /// Otherwise the screen shows only [diff]'s added and removed
  /// permissions.
  final bool fullConsent;

  /// What becomes of the user's choice of any website.
  final AnyWebsiteAfterUpdate anyWebsite;

  /// Spec text shown on the full consent screen of such an update.
  static const sameAuthorWarning =
      'Golpo cannot confirm this update is from the same author';

  @override
  String toString() =>
      'UpdateConsentDetails(from $installedVersion, '
      '${fullConsent ? 'full' : 'changes only'}, $diff)';
}

/// [hex] in groups of four characters separated by spaces.
String displayFingerprint(String hex) {
  final b = StringBuffer();
  for (var i = 0; i < hex.length; i += 4) {
    if (i > 0) b.write(' ');
    b.write(hex.substring(i, i + 4 > hex.length ? hex.length : i + 4));
  }
  return b.toString();
}
