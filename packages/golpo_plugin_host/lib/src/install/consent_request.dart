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
import 'publisher_keys.dart';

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
    required this.sourceKind,
    required this.sourceOrigin,
  }) : capabilities = List.unmodifiable(capabilities),
       networkDomains = List.unmodifiable(networkDomains),
       signInDomains = List.unmodifiable(signInDomains);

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
    sourceKind: source.kind,
    sourceOrigin: source.origin,
  );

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

  /// Where the package came from.
  final InstallSourceKind sourceKind;

  /// The source's address (file name, URL, repository), bounded.
  final String sourceOrigin;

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

/// [hex] in groups of four characters separated by spaces.
String displayFingerprint(String hex) {
  final b = StringBuffer();
  for (var i = 0; i < hex.length; i += 4) {
    if (i > 0) b.write(' ');
    b.write(hex.substring(i, i + 4 > hex.length ? hex.length : i + 4));
  }
  return b.toString();
}
