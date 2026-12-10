/// The shipped revocation list: format, strict parsing, signature check and
/// constant-time lookups (task 5.3 of add-plugin-runtime; design D9
/// "Revocation (v1)" and D18; plugin-management spec, "Revocation").
///
/// **Asset.** The list ships inside the app as
/// `packages/golpo_plugin_host/assets/trust/revoked.json`
/// ([revocationListAssetPath]; the Flutter asset key is
/// [revocationListAssetKey]). There is no network fetch in v1 (D18): a new
/// list reaches users only with an app release. This package is pure Dart:
/// the app loads the bytes and hands them to `RevocationService.load`.
///
/// **Format.** One strict JSON object (no duplicate keys, no BOM, no
/// trailing data), at most [maxRevocationListBytes], with exactly these
/// members:
///
/// ```json
/// {
///   "list": {
///     "type": "golpo-revocation-list",
///     "version": 1,
///     "sequence": 1,
///     "packages": [{"bundleSha256": "<64 lowercase hex>", "reason": "..."}],
///     "keys": [{"keyId": "ed25519:<key>", "reason": "..."}],
///     "plugins": [
///       {"pluginId": "org.example.plugin", "versions": ["1.2.3"],
///        "reason": "..."}
///     ]
///   },
///   "keyId": "ed25519:<first-party key>",
///   "alg": "ed25519",
///   "sig": "<86 base64url characters>"
/// }
/// ```
///
/// * `list` holds exactly the six members above, all required (the arrays
///   may be empty). A `type` other than [revocationListType] is malformed; a
///   `version` other than [revocationListVersion] is
///   [RevocationListFailure.unsupportedVersion] (a newer format must bump
///   the version, and this app then keeps its last verified list).
/// * `sequence` is an integer from 1 to [maxRevocationSequence]; every list
///   the owner releases has a higher one than the last.
/// * A **package** entry revokes one package by its *package hash*: the
///   SHA-256 of the plugin's bundle, as its manifest declares it in
///   `bundle.sha256` and the verifier checks it (`PackageHashes.bundle`).
///   It is the same for an archive and an unpacked source, and it keeps
///   matching when the same bundle is wrapped in another manifest.
/// * A **key** entry revokes a publisher (or first-party) key: every package
///   it signed, every rotation through it, and every list it signs.
/// * A **plugin** entry revokes a plugin id: all versions when `versions` is
///   absent, otherwise exactly the listed versions (1 to
///   [maxRevokedVersionsPerPlugin] distinct semantic versions without build
///   metadata; a query's build metadata is ignored, as semver precedence
///   does, so `1.2.3+rebuild` is revoked with `1.2.3`). Plugin ids of
///   unsigned plugins are not authenticated, so an id entry over-blocks
///   rather than under-blocks; it never replaces a hash or key entry.
/// * Each kind lists a value at most once; all kinds together hold at most
///   [maxRevocationEntries] entries.
/// * Every `reason` is shown to the user (`Disabled by Golpo: <reason>`): 1
///   to [maxRevocationReasonLength] characters that `sanitizeDisplayText`
///   would not change (no control, format, bidirectional or zero-width
///   characters, no line breaks, no leading or trailing space). A reason
///   that is not clean is refused, not cleaned: the list is signed, so the
///   owner fixes it.
/// * `keyId` names the signing key, which must be one of the shipped
///   first-party keys; `sig` is its Ed25519 signature (strict rules) over
///   [revocationSignaturePrefix] followed by the RFC 8785 canonical form of
///   `list` (UTF-8). The prefix separates the domains: no manifest signature
///   (canonical JSON, starting with `{`) and no key rotation statement
///   (prefix `golpo-key-rotation-v1\n`) can ever be a valid list signature.
///
/// Structural checks all run before the one signature verification.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../install/ed25519_strict.dart';
import '../install/package_integrity.dart';
import '../install/publisher_keys.dart';
import '../install/signature_file.dart';
import 'first_party_keys.dart';

/// Path of the revocation list inside `packages/golpo_plugin_host/`.
const revocationListAssetPath = 'assets/trust/revoked.json';

/// The Flutter asset key of the revocation list.
const revocationListAssetKey =
    'packages/golpo_plugin_host/$revocationListAssetPath';

/// The `type` member of a list.
const revocationListType = 'golpo-revocation-list';

/// The only supported list `version`.
const revocationListVersion = 1;

/// Bytes signed before the canonical list (domain separation).
const revocationSignaturePrefix = 'golpo-revocation-list-v1\n';

/// Largest accepted list file.
const maxRevocationListBytes = 256 * 1024;

/// Most entries of all kinds together.
const maxRevocationEntries = 4096;

/// Most versions one plugin entry may list.
const maxRevokedVersionsPerPlugin = 64;

/// Longest accepted `reason`, in characters (Unicode code points).
const maxRevocationReasonLength = 200;

/// Largest accepted `sequence`.
const maxRevocationSequence = 0x7fffffff;

/// Nesting of the format: file, list, entry array, entry, versions.
const _maxDepth = 5;

/// Why a revocation list is not used. Fixed values the app can log and
/// show; never content from the file.
enum RevocationListFailure {
  /// The shipped list could not be read (no asset).
  missing,

  /// The file does not follow the format.
  malformed,

  /// The list has another `version` than [revocationListVersion].
  unsupportedVersion,

  /// The signing key is not a shipped first-party key.
  unknownSigner,

  /// The signing key is revoked (by this list or by the last verified one).
  revokedSigner,

  /// The signature does not verify.
  badSignature,

  /// The list's sequence is lower than the last accepted one (for example
  /// after an app downgrade).
  rollback,

  /// The list has the last accepted sequence but other content: a sequence
  /// names exactly one list.
  sequenceReused,

  /// The stored last verified list is unreadable; it is ignored.
  storedStateCorrupt,
}

/// One revocation, with the reason shown to the user.
sealed class Revocation {
  const Revocation(this.reason);

  /// Display-safe reason (`Disabled by Golpo: <reason>`).
  final String reason;
}

/// A package revoked by its bundle hash.
final class PackageRevocation extends Revocation {
  const PackageRevocation(this.bundleSha256, super.reason);

  /// Lowercase hex SHA-256 of the bundle.
  final String bundleSha256;

  @override
  String toString() => 'PackageRevocation($bundleSha256)';
}

/// A revoked signing key.
final class KeyRevocation extends Revocation {
  const KeyRevocation(this.keyId, super.reason);

  final String keyId;

  @override
  String toString() => 'KeyRevocation($keyId)';
}

/// A revoked plugin id, for all versions or for [versions] only.
final class PluginRevocation extends Revocation {
  PluginRevocation(this.pluginId, List<String>? versions, String reason)
    : versions = versions == null ? null : List.unmodifiable(versions),
      super(reason);

  final String pluginId;

  /// The revoked versions (without build metadata); null: every version.
  final List<String>? versions;

  @override
  String toString() =>
      'PluginRevocation($pluginId, ${versions?.join(', ') ?? 'all'})';
}

/// A well-formed revocation list. Being well-formed says nothing about its
/// signature: see [verify].
final class RevocationList {
  RevocationList._({
    required this.sequence,
    required this.signerKeyId,
    required List<PackageRevocation> packages,
    required List<KeyRevocation> keys,
    required List<PluginRevocation> plugins,
    required Uint8List signatureBytes,
    required Uint8List message,
  }) : packages = List.unmodifiable(packages),
       keys = List.unmodifiable(keys),
       plugins = List.unmodifiable(plugins),
       _signature = signatureBytes,
       _signedMessage = message,
       digest = hexOf(const DartSha256().hashSync(message).bytes),
       _byHash = {for (final p in packages) p.bundleSha256: p},
       _byKey = {for (final k in keys) k.keyId: k},
       _byPlugin = {for (final p in plugins) p.pluginId: p},
       _versions = {
         for (final p in plugins)
           if (p.versions case final List<String> v) p.pluginId: v.toSet(),
       };

  /// The list's position in the release history.
  final int sequence;

  /// The key id the list says signed it.
  final String signerKeyId;

  final List<PackageRevocation> packages;
  final List<KeyRevocation> keys;
  final List<PluginRevocation> plugins;

  /// Lowercase hex SHA-256 of the signed message (prefix and canonical
  /// list): identifies the list's content independently of its formatting
  /// and of which first-party key signed it.
  final String digest;

  final Uint8List _signature;
  final Uint8List _signedMessage;
  final Map<String, PackageRevocation> _byHash;
  final Map<String, KeyRevocation> _byKey;
  final Map<String, PluginRevocation> _byPlugin;
  final Map<String, Set<String>> _versions;

  /// Number of entries of all kinds.
  int get length => packages.length + keys.length + plugins.length;

  /// A copy of the bytes the signature covers.
  Uint8List get signedMessage => Uint8List.fromList(_signedMessage);

  /// The revocation of the package whose bundle hashes to [bundleSha256].
  PackageRevocation? packageRevocation(String bundleSha256) =>
      _byHash[bundleSha256];

  /// The revocation of [keyId].
  KeyRevocation? keyRevocation(String keyId) => _byKey[keyId];

  /// The revocation of [pluginId]: without [version], only an all-versions
  /// entry; with it, also an entry listing that version (build metadata
  /// ignored).
  PluginRevocation? pluginRevocation(
    String pluginId, {
    SemanticVersion? version,
  }) {
    final entry = _byPlugin[pluginId];
    if (entry == null) return null;
    final versions = _versions[pluginId];
    if (versions == null) return entry;
    if (version == null) return null;
    return versions.contains(revocationVersionKey(version)) ? entry : null;
  }

  /// Parses [bytes] strictly. Throws [RevocationListFormatException] (with
  /// [RevocationListFailure.malformed] or
  /// [RevocationListFailure.unsupportedVersion]) on any deviation.
  static RevocationList parse(List<int> bytes) {
    Never bad(String reason) => throw RevocationListFormatException(reason);

    final Object? json;
    try {
      json = decodeStrictJson(
        bytes,
        maxBytes: maxRevocationListBytes,
        maxDepth: _maxDepth,
      );
    } on StrictJsonException {
      bad('the list file is not strict JSON within the size limit');
    }
    if (json is! Map<String, Object?> ||
        json.length != 4 ||
        json['alg'] != signatureAlgorithm ||
        json['keyId'] is! String ||
        json['sig'] is! String ||
        json['list'] is! Map<String, Object?>) {
      bad('the list file must hold exactly list, keyId, alg ed25519 and sig');
    }
    final signer = PublisherKey.fromKeyId(json['keyId']! as String);
    if (signer == null) {
      bad('keyId is not a key id of an acceptable Ed25519 key');
    }
    final signature = decodeBase64UrlUnpadded(
      json['sig']! as String,
      ed25519SignatureLength,
    );
    if (signature == null) {
      bad('sig is not a canonical unpadded base64url Ed25519 signature');
    }
    final body = json['list']! as Map<String, Object?>;
    if (body['type'] != revocationListType) {
      bad('the list type is not $revocationListType');
    }
    final version = body['version'];
    // `is int` first: 1.0 == 1 in Dart, and 1.0 is not the spelling.
    if (version is! int) bad('version must be an integer');
    if (version != revocationListVersion) {
      throw const RevocationListFormatException(
        'unsupported list version',
        RevocationListFailure.unsupportedVersion,
      );
    }
    const members = {
      'type',
      'version',
      'sequence',
      'packages',
      'keys',
      'plugins',
    };
    if (body.length != members.length || !body.keys.every(members.contains)) {
      bad(
        'the list must hold exactly type, version, sequence, packages, keys '
        'and plugins',
      );
    }
    final sequence = body['sequence'];
    if (sequence is! int || sequence < 1 || sequence > maxRevocationSequence) {
      bad('sequence must be an integer from 1 to $maxRevocationSequence');
    }
    final rawPackages = body['packages'];
    final rawKeys = body['keys'];
    final rawPlugins = body['plugins'];
    if (rawPackages is! List<Object?> ||
        rawKeys is! List<Object?> ||
        rawPlugins is! List<Object?>) {
      bad('packages, keys and plugins must be arrays');
    }
    if (rawPackages.length + rawKeys.length + rawPlugins.length >
        maxRevocationEntries) {
      bad('the list holds more than $maxRevocationEntries entries');
    }

    final packages = <PackageRevocation>[];
    final hashes = <String>{};
    for (final raw in rawPackages) {
      final e = _entry(raw, 'bundleSha256');
      final hash = e['bundleSha256'];
      if (hash is! String || !isSha256Hex(hash)) {
        bad('bundleSha256 must be 64 lowercase hex digits');
      }
      if (!hashes.add(hash)) bad('a package hash is listed twice');
      packages.add(PackageRevocation(hash, _reason(e['reason'])));
    }

    final keys = <KeyRevocation>[];
    final keyIds = <String>{};
    for (final raw in rawKeys) {
      final e = _entry(raw, 'keyId');
      final id = e['keyId'];
      if (id is! String || PublisherKey.fromKeyId(id) == null) {
        bad('keyId must be a key id of an acceptable Ed25519 key');
      }
      if (!keyIds.add(id)) bad('a key is listed twice');
      keys.add(KeyRevocation(id, _reason(e['reason'])));
    }

    final plugins = <PluginRevocation>[];
    final pluginIds = <String>{};
    for (final raw in rawPlugins) {
      final e = _entry(raw, 'pluginId', optional: 'versions');
      final id = e['pluginId'];
      if (id is! String || identityErrors(id: id).isNotEmpty) {
        bad('pluginId must be a valid plugin id');
      }
      if (!pluginIds.add(id)) bad('a plugin id is listed twice');
      List<String>? versions;
      if (e.containsKey('versions')) {
        final rawVersions = e['versions'];
        if (rawVersions is! List<Object?> ||
            rawVersions.isEmpty ||
            rawVersions.length > maxRevokedVersionsPerPlugin) {
          bad('versions must list 1 to $maxRevokedVersionsPerPlugin versions');
        }
        versions = [];
        for (final v in rawVersions) {
          final parsed = v is String ? SemanticVersion.tryParse(v) : null;
          if (parsed == null ||
              parsed.build.isNotEmpty ||
              revocationVersionKey(parsed) != v) {
            bad('a version is not a semantic version without build metadata');
          }
          if (versions.contains(v)) bad('a version is listed twice');
          versions.add(v as String);
        }
      }
      plugins.add(PluginRevocation(id, versions, _reason(e['reason'])));
    }

    final Uint8List canonical;
    try {
      canonical = canonicalJson(body);
    } on CanonicalJsonException {
      bad('the list has no canonical form');
    }
    return RevocationList._(
      sequence: sequence,
      signerKeyId: signer.keyId,
      packages: packages,
      keys: keys,
      plugins: plugins,
      signatureBytes: signature,
      message: Uint8List.fromList([
        ...utf8.encode(revocationSignaturePrefix),
        ...canonical,
      ]),
    );
  }

  /// Checks the list against the shipped [firstParty] keys: the signer must
  /// be one of them, must not be revoked by this list itself, and the
  /// signature must verify under the strict Ed25519 rules. Returns null when
  /// it does, otherwise why not.
  Future<RevocationListFailure?> verify(FirstPartyKeys firstParty) async {
    final signer = firstParty.keys
        .where((k) => k.keyId == signerKeyId)
        .firstOrNull;
    if (signer == null) return RevocationListFailure.unknownSigner;
    if (_byKey.containsKey(signerKeyId)) {
      return RevocationListFailure.revokedSigner;
    }
    final ok = await verifyEd25519Strict(
      message: _signedMessage,
      signature: _signature,
      publicKey: signer.publicKey,
    );
    return ok ? null : RevocationListFailure.badSignature;
  }

  /// The `list` object of a list (for the signing tool and tests).
  static Map<String, Object?> body({
    required int sequence,
    List<Map<String, Object?>> packages = const [],
    List<Map<String, Object?>> keys = const [],
    List<Map<String, Object?>> plugins = const [],
  }) => {
    'type': revocationListType,
    'version': revocationListVersion,
    'sequence': sequence,
    'packages': packages,
    'keys': keys,
    'plugins': plugins,
  };

  /// The bytes a signer signs for [body].
  static Uint8List messageToSign(Map<String, Object?> body) =>
      Uint8List.fromList([
        ...utf8.encode(revocationSignaturePrefix),
        ...canonicalJson(body),
      ]);

  /// A list file for [body] signed by [keyId] with [signature], indented
  /// for review in a diff, with a final newline.
  static Uint8List encode(
    Map<String, Object?> body, {
    required String keyId,
    required List<int> signature,
  }) => utf8.encode(
    '${const JsonEncoder.withIndent('  ').convert({'list': body, 'keyId': keyId, 'alg': signatureAlgorithm, 'sig': encodeBase64UrlUnpadded(signature)})}\n',
  );

  @override
  String toString() =>
      'RevocationList(#$sequence, $length entries, $signerKeyId)';
}

/// The version text a plugin entry uses for [version]: the semantic version
/// without build metadata.
String revocationVersionKey(SemanticVersion version) =>
    '${version.major}.${version.minor}.${version.patch}'
    '${version.preRelease.isEmpty ? '' : '-${version.preRelease.join('.')}'}';

/// An entry object with exactly [key], `reason` and, when given,
/// [optional].
Map<String, Object?> _entry(Object? raw, String key, {String? optional}) {
  if (raw is! Map<String, Object?> ||
      !raw.containsKey(key) ||
      !raw.containsKey('reason') ||
      raw.length !=
          2 + (optional != null && raw.containsKey(optional) ? 1 : 0)) {
    throw RevocationListFormatException(
      'an entry must hold exactly $key, reason'
      '${optional == null ? '' : ' and optionally $optional'}',
    );
  }
  return raw;
}

String _reason(Object? raw) {
  if (raw is! String ||
      raw.runes.length > maxRevocationReasonLength ||
      sanitizeDisplayText(raw) != raw) {
    throw const RevocationListFormatException(
      'a reason must be 1 to $maxRevocationReasonLength display-safe '
      'characters on one line',
    );
  }
  return raw;
}

/// A revocation list file that does not follow the format. [reason] is
/// fixed text, never content from the file.
final class RevocationListFormatException implements Exception {
  const RevocationListFormatException(
    this.reason, [
    this.failure = RevocationListFailure.malformed,
  ]);

  final String reason;

  /// [RevocationListFailure.malformed] or
  /// [RevocationListFailure.unsupportedVersion].
  final RevocationListFailure failure;

  @override
  String toString() => 'RevocationListFormatException: $reason';
}
