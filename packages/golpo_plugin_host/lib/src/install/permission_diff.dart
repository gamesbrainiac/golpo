/// The permission difference between an installed plugin and an update
/// (task 5.6 of add-plugin-runtime; design D9, D12 T1/T2/T10;
/// plugin-management spec, "Updates with permission re-consent": "If the
/// update adds capabilities, domains, sign-in domains or secure storage, the
/// user MUST approve a screen showing only the added and removed permissions
/// first").
///
/// [PermissionDiff.between] is a pure function of the two verified
/// manifests and the two signers. What counts as an addition is decided by
/// what the new version can reach, not by how the lists are written:
///
/// * **Capabilities**: set difference, in manifest order.
/// * **Network domains**: a new pattern is *added* unless the old allowlist
///   already matches every host it matches. An exact host is covered by the
///   same exact host or by an old single-label wildcard that matches it
///   (`*.example.com` covers `api.example.com`); a wildcard is covered only
///   by the same wildcard (no finite list of hosts covers a wildcard, and a
///   single-label wildcard never covers another one). The entry `*` (any
///   public website) is covered only by itself and covers every public
///   name, so gaining it is an addition and dropping it a removal only. So
///   `api.example.com` -> `*.example.com` is an addition (widening), and
///   `*.example.com` -> `api.example.com` is a removal only. Removed
///   patterns are computed the same way in the other direction. Patterns
///   are compared in their normalised form (lowercase, A-labels), so a
///   re-spelling of the same host is no change.
/// * **Sign-in domains**: the normalised `permissions.signIn` hosts (exact
///   hosts only), set difference.
/// * **Secure storage**: gained or lost.
/// * **Trust and signer**: the trust level and key before and after.
///
/// **Re-consent** ([PermissionDiff.requiresConsent]) is required when the
/// update adds a capability, a network domain, a sign-in domain or secure
/// storage (the spec's list), and also when the trust level drops from
/// first-party to unverified (decided: the user consented to a plugin Golpo
/// vouched for; a rotation to a key Golpo does not ship is a new kind of
/// trust, so the badge change is shown and approved). Removals alone never
/// need consent. The plugin API version, settings and descriptive fields
/// (name, description, author) are reported where useful but do not force
/// re-consent: the spec does not count them, the host members a newer API
/// minor adds are still gated by the same capabilities and permissions, and
/// settings grant nothing.
library;

import 'package:golpo_core/golpo_core.dart';

import 'publisher_keys.dart';

/// What changes in what a plugin may do when [before] is replaced by
/// [after]. Immutable.
final class PermissionDiff {
  PermissionDiff._({
    required List<PluginCapability> addedCapabilities,
    required List<PluginCapability> removedCapabilities,
    required List<String> addedNetworkDomains,
    required List<String> removedNetworkDomains,
    required List<String> addedSignInDomains,
    required List<String> removedSignInDomains,
    required this.secureStorageGained,
    required this.secureStorageLost,
    required this.trustBefore,
    required this.trustAfter,
    required this.signerBefore,
    required this.signerAfter,
    required this.apiVersionBefore,
    required this.apiVersionAfter,
  }) : addedCapabilities = List.unmodifiable(addedCapabilities),
       removedCapabilities = List.unmodifiable(removedCapabilities),
       addedNetworkDomains = List.unmodifiable(addedNetworkDomains),
       removedNetworkDomains = List.unmodifiable(removedNetworkDomains),
       addedSignInDomains = List.unmodifiable(addedSignInDomains),
       removedSignInDomains = List.unmodifiable(removedSignInDomains);

  /// The difference from the installed manifest [before] (trust
  /// [trustBefore], signed by [signerBefore], null: unsigned) to the offered
  /// manifest [after] (trust [trustAfter], signed by [signerAfter]).
  factory PermissionDiff.between({
    required PluginManifest before,
    required PluginManifest after,
    required TrustLevel trustBefore,
    required TrustLevel trustAfter,
    required String? signerBefore,
    required String? signerAfter,
  }) {
    final oldCaps = before.capabilities.toSet();
    final newCaps = after.capabilities.toSet();
    final oldNet = _patterns(before.permissions.network);
    final newNet = _patterns(after.permissions.network);
    final oldSignIn = before.permissions.signInDomains.toSet();
    final newSignIn = after.permissions.signInDomains.toSet();
    return PermissionDiff._(
      addedCapabilities: [
        for (final c in after.capabilities)
          if (!oldCaps.contains(c)) c,
      ],
      removedCapabilities: [
        for (final c in before.capabilities)
          if (!newCaps.contains(c)) c,
      ],
      addedNetworkDomains: [
        for (final p in newNet)
          if (!_covered(p, oldNet)) p.text,
      ],
      removedNetworkDomains: [
        for (final p in oldNet)
          if (!_covered(p, newNet)) p.text,
      ],
      addedSignInDomains: [
        for (final d in after.permissions.signInDomains)
          if (!oldSignIn.contains(d)) d,
      ],
      removedSignInDomains: [
        for (final d in before.permissions.signInDomains)
          if (!newSignIn.contains(d)) d,
      ],
      secureStorageGained:
          after.permissions.secureStorage && !before.permissions.secureStorage,
      secureStorageLost:
          before.permissions.secureStorage && !after.permissions.secureStorage,
      trustBefore: trustBefore,
      trustAfter: trustAfter,
      signerBefore: signerBefore,
      signerAfter: signerAfter,
      apiVersionBefore: before.apiVersion,
      apiVersionAfter: after.apiVersion,
    );
  }

  /// Capabilities the update adds, in the new manifest's order.
  final List<PluginCapability> addedCapabilities;

  /// Capabilities the update drops, in the old manifest's order.
  final List<PluginCapability> removedCapabilities;

  /// Network patterns (normalised) that let the update reach hosts the
  /// installed version could not, including widenings (an exact host
  /// replaced by a wildcard over it).
  final List<String> addedNetworkDomains;

  /// Old network patterns (normalised) the update can no longer fully
  /// reach.
  final List<String> removedNetworkDomains;

  /// Sign-in hosts the update adds.
  final List<String> addedSignInDomains;

  /// Sign-in hosts the update drops.
  final List<String> removedSignInDomains;

  /// The update declares secure storage and the installed version did not.
  final bool secureStorageGained;

  /// The installed version declared secure storage and the update does not.
  final bool secureStorageLost;

  final TrustLevel trustBefore;
  final TrustLevel trustAfter;

  /// The installed version's signer key id; null when unsigned.
  final String? signerBefore;

  /// The update's signer key id; null when unsigned.
  final String? signerAfter;

  final ApiVersion apiVersionBefore;
  final ApiVersion apiVersionAfter;

  /// The trust level drops from first-party to unverified.
  bool get trustLowered =>
      trustBefore == TrustLevel.firstParty &&
      trustAfter == TrustLevel.unverified;

  /// The package is signed by another key (or signed vs unsigned changed).
  bool get signerChanged => signerBefore != signerAfter;

  /// Whether anything grants more access than before.
  bool get hasAdditions =>
      addedCapabilities.isNotEmpty ||
      addedNetworkDomains.isNotEmpty ||
      addedSignInDomains.isNotEmpty ||
      secureStorageGained;

  /// Whether anything is taken away.
  bool get hasRemovals =>
      removedCapabilities.isNotEmpty ||
      removedNetworkDomains.isNotEmpty ||
      removedSignInDomains.isNotEmpty ||
      secureStorageLost;

  /// Whether the user must approve the permission-change screen before the
  /// update is applied (see the library comment).
  bool get requiresConsent => hasAdditions || trustLowered;

  /// Whether the sign-in hosts changed: anything derived from the old list
  /// (the sign-in service's `SignInDomains`) must be rebuilt.
  bool get signInDomainsChanged =>
      addedSignInDomains.isNotEmpty || removedSignInDomains.isNotEmpty;

  /// Nothing about permissions, trust or signer changes.
  bool get isEmpty =>
      !hasAdditions &&
      !hasRemovals &&
      trustBefore == trustAfter &&
      !signerChanged;

  @override
  String toString() =>
      'PermissionDiff(+caps ${_names(addedCapabilities)}, '
      '-caps ${_names(removedCapabilities)}, +net $addedNetworkDomains, '
      '-net $removedNetworkDomains, +signIn $addedSignInDomains, '
      '-signIn $removedSignInDomains, '
      'secureStorage ${secureStorageGained
          ? '+'
          : secureStorageLost
          ? '-'
          : '='}, '
      'trust ${trustBefore.name}->${trustAfter.name}, '
      'signer ${signerChanged ? 'changed' : 'same'})';
}

List<String> _names(List<PluginCapability> caps) => [
  for (final c in caps) c.wireName,
];

/// A declared network pattern: parsed when valid. A pattern that does not
/// parse (impossible for a validated manifest) is kept as written and
/// treated as covering nothing and covered by nothing, so it always shows
/// up as a change (fail closed).
final class _Pattern {
  _Pattern(this.text, this.parsed);

  final String text;
  final DomainPattern? parsed;
}

List<_Pattern> _patterns(List<String> declared) {
  final out = <_Pattern>[];
  final seen = <String>{};
  for (final text in declared) {
    DomainPattern? parsed;
    try {
      parsed = DomainPattern.parse(text, allowAnyHost: true);
    } on DomainPatternException {
      parsed = null;
    }
    final normal = parsed?.toString() ?? text;
    if (seen.add(normal)) out.add(_Pattern(normal, parsed));
  }
  return out;
}

/// Whether every host [p] matches is matched by some pattern of [by].
bool _covered(_Pattern p, List<_Pattern> by) {
  final pattern = p.parsed;
  if (pattern == null) return false;
  for (final q in by) {
    final other = q.parsed;
    if (other == null) continue;
    if (other == pattern) return true;
    if (!pattern.isWildcard && other.matches(pattern.host)) return true;
    // Every host of a wildcard ends in the same labels, so one stands for
    // all of them.
    if (pattern.isWildcard &&
        other.isAnyHost &&
        other.matches('www.${pattern.host}')) {
      return true;
    }
  }
  return false;
}
