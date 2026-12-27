/// The shipped first-party public key and two-level trust classification
/// (task 5.2 of add-plugin-runtime; design D9; plugin-management spec,
/// "Trust levels").
///
/// **Asset.** The app ships the first-party public key in
/// `packages/golpo_plugin_host/assets/trust/first_party_keys.json`
/// ([firstPartyKeysAssetPath] inside this package; the Flutter asset key is
/// [firstPartyKeysAssetKey]). This package is pure Dart and cannot load
/// Flutter assets: the app loads the bytes and hands them to
/// [FirstPartyKeys.parse]; tests read the file from disk.
///
/// **Format** (strict JSON, at most [maxFirstPartyKeysBytes], exactly these
/// members):
///
/// ```json
/// {"format": "golpo-first-party-keys", "version": 1, "keys": ["ed25519:..."]}
/// ```
///
/// `keys` holds 1 to [maxFirstPartyKeys] distinct key ids (see
/// `publisher_keys.dart`). More than one key exists only so an app release
/// can carry the old and the new key while the owner replaces the key
/// (design D9: "compromise is handled by an app release shipping a new key
/// and a revocation list entry").
///
/// **Classification.** [classifyTrust]: a package is `firstParty` only when
/// its signature verified under one of these keys; any other key, and no
/// signature, is `unverified`. The keyring returned by
/// [FirstPartyKeys.keyring] knows only these keys, so `PackageVerifier`
/// reports every other verified signature as `PublisherSigned` with its key
/// kept for pinning. There is no other way to become first-party: a rotation
/// statement moves a plugin's pin, never its trust level.
///
/// **Development placeholder.** No production first-party key has been
/// generated yet (the owner holds it offline; `openspec/config.yaml`). Until
/// the owner replaces the asset, it holds the TEST ONLY fixture first-party
/// key, whose private half is public in
/// `packages/golpo_plugin_host/test/fixtures/packages/keys/keys.json`.
/// [FirstPartyKeys.parse] therefore refuses, in a product (release) build,
/// any key listed in [testOnlyKeyIds] by throwing
/// [PlaceholderFirstPartyKeyError]: a release build can never treat a TEST
/// ONLY key as first-party. See `docs/first-party-key.md`.
///
/// **Development builds.** The owner signs Golpo's plugins only before a
/// release, so a plugin that changed since is in the repository signed with
/// the TEST ONLY key. The app loads its keys with [FirstPartyKeys.ofApp],
/// which in a build that is not a product build trusts [developmentKeyId]
/// beside the shipped key. A product build has no such rule: [isProductBuild]
/// is a compile-time constant, so the branch is not even in its code.
library;

import 'package:golpo_core/golpo_core.dart';

import '../install/package_verifier.dart';
import '../install/publisher_keys.dart';
import '../policy.dart';

/// Path of the first-party key file inside `packages/golpo_plugin_host/`.
const firstPartyKeysAssetPath = 'assets/trust/first_party_keys.json';

/// The Flutter asset key of the first-party key file (what the app passes to
/// its asset bundle).
const firstPartyKeysAssetKey =
    'packages/golpo_plugin_host/$firstPartyKeysAssetPath';

/// The `format` member of the key file.
const firstPartyKeysFormat = 'golpo-first-party-keys';

/// The only supported `version` of the key file.
const firstPartyKeysVersion = 1;

/// The TEST ONLY first-party key, with which `tools/bundle-plugins.sh` signs
/// the plugins of a development build; one of [testOnlyKeyIds].
const developmentKeyId = 'ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w';

/// Key ids of the TEST ONLY fixture keys (`tools/plugin-fixtures/`): their
/// seeds are public, so no release build may trust them. The first one is
/// the development placeholder shipped in the asset until the owner provides
/// the production key.
const testOnlyKeyIds = <String>{
  // golpo TEST ONLY first-party key (the development placeholder).
  'ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w',
  // golpo TEST ONLY pinned publisher key.
  'ed25519:YzzhAvOr2ZzhgSVz7vhOPMh9uPtO1L9UhVtQNJ5Tonw',
  // golpo TEST ONLY unknown publisher key.
  'ed25519:VpTSE6v2WMviQ5guhqhC6jZOvR-NF__NIoTrPU33aKk',
};

/// Whether this program is a product (release) build. Flutter release
/// builds define `dart.vm.product`; debug, profile and test runs do not.
const bool isProductBuild = bool.fromEnvironment('dart.vm.product');

/// The first-party public keys the app ships.
final class FirstPartyKeys {
  FirstPartyKeys._(List<PublisherKey> keys)
    : keys = List.unmodifiable(keys),
      _ids = {for (final k in keys) k.keyId};

  /// Parses the key file [bytes] strictly. Throws [FirstPartyKeysException]
  /// on any deviation from the format.
  ///
  /// When [productBuild] is true (the default in a release build) a key in
  /// [testOnlyKeyIds] throws [PlaceholderFirstPartyKeyError] instead of
  /// being trusted.
  static FirstPartyKeys parse(
    List<int> bytes, {
    bool productBuild = isProductBuild,
  }) {
    final Object? json;
    try {
      json = decodeStrictJson(
        bytes,
        maxBytes: maxFirstPartyKeysBytes,
        maxDepth: 2,
      );
    } on StrictJsonException {
      throw const FirstPartyKeysException('the key file is not strict JSON');
    }
    if (json is! Map<String, Object?> ||
        json.length != 3 ||
        json['format'] != firstPartyKeysFormat ||
        // `is int` first: 1.0 == 1 in Dart, and 1.0 is not the spelling.
        json['version'] is! int ||
        json['version'] != firstPartyKeysVersion ||
        json['keys'] is! List<Object?>) {
      throw const FirstPartyKeysException(
        'the key file must hold exactly format, version 1 and keys',
      );
    }
    final list = json['keys']! as List<Object?>;
    if (list.isEmpty || list.length > maxFirstPartyKeys) {
      throw const FirstPartyKeysException(
        'the key file must list 1 to $maxFirstPartyKeys keys',
      );
    }
    final keys = <PublisherKey>[];
    for (final id in list) {
      final key = id is String ? PublisherKey.fromKeyId(id) : null;
      if (key == null) {
        throw const FirstPartyKeysException(
          'a key is not a well-formed key id of an acceptable Ed25519 key',
        );
      }
      if (keys.contains(key)) {
        throw const FirstPartyKeysException('a key is listed twice');
      }
      keys.add(key);
    }
    final result = FirstPartyKeys._(keys);
    if (productBuild && result.isDevelopmentPlaceholder) {
      throw PlaceholderFirstPartyKeyError();
    }
    return result;
  }

  /// The keys this build of the app trusts: those of the shipped key file
  /// ([parse], with the same refusals), and in a development build also
  /// [developmentKeyId].
  ///
  /// A product build never adds it, whatever [productBuild] says.
  static FirstPartyKeys ofApp(
    List<int> bytes, {
    bool productBuild = isProductBuild,
  }) {
    final shipped = parse(bytes, productBuild: isProductBuild || productBuild);
    if (isProductBuild || productBuild || shipped.contains(developmentKeyId)) {
      return shipped;
    }
    return FirstPartyKeys._([
      ...shipped.keys,
      PublisherKey.fromKeyId(developmentKeyId)!,
    ]);
  }

  /// Keys for tests and for hosts that build the set in code. The same
  /// [productBuild] rule as [parse] applies.
  static FirstPartyKeys of(
    Iterable<PublisherKey> keys, {
    bool productBuild = isProductBuild,
  }) {
    final list = keys.toList();
    if (list.isEmpty ||
        list.length > maxFirstPartyKeys ||
        list.toSet().length != list.length) {
      throw ArgumentError.value(
        list.length,
        'keys',
        'must be 1 to $maxFirstPartyKeys distinct keys',
      );
    }
    final result = FirstPartyKeys._(list);
    if (productBuild && result.isDevelopmentPlaceholder) {
      throw PlaceholderFirstPartyKeyError();
    }
    return result;
  }

  /// The keys, in file order.
  final List<PublisherKey> keys;

  final Set<String> _ids;

  /// Whether [keyId] is a first-party key. Compares the full key id.
  bool contains(String keyId) => _ids.contains(keyId);

  /// Whether any key is a TEST ONLY key, that is the development
  /// placeholder (or another public test key) is shipped.
  bool get isDevelopmentPlaceholder => _ids.any(testOnlyKeyIds.contains);

  /// A keyring that knows exactly these keys, as first-party, for
  /// `PackageVerifier`.
  PublisherKeyring get keyring => InMemoryKeyring([
    for (final k in keys) KeyringEntry(k, TrustLevel.firstParty),
  ]);
}

/// The trust level of a package whose signature verified under [signer]
/// (null: unsigned): `firstParty` exactly when [signer] is one of
/// [firstParty], `unverified` otherwise.
TrustLevel classifyTrust(PublisherKey? signer, FirstPartyKeys firstParty) =>
    signer != null && firstParty.contains(signer.keyId)
    ? TrustLevel.firstParty
    : TrustLevel.unverified;

/// Re-derives the trust of a verified package from [firstParty] alone,
/// ignoring whatever keyring verified it: what an installer should record.
TrustLevel classifyPackageTrust(
  PackageTrust trust,
  FirstPartyKeys firstParty,
) => classifyTrust(trust.publisherKey, firstParty);

/// A first-party key file that does not follow the format. [reason] is
/// fixed text, never content from the file.
final class FirstPartyKeysException implements Exception {
  const FirstPartyKeysException(this.reason);

  final String reason;

  @override
  String toString() => 'FirstPartyKeysException: $reason';
}

/// A product build was given a TEST ONLY key as first-party key: the
/// development placeholder was not replaced by the owner's production key.
final class PlaceholderFirstPartyKeyError extends Error {
  @override
  String toString() =>
      'PlaceholderFirstPartyKeyError: the first-party key is the TEST ONLY '
      'development placeholder; a release build must ship the owner\'s '
      'production key (docs/first-party-key.md)';
}
