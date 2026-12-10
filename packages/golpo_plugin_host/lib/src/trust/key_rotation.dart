/// Key rotation statements (task 5.2 of add-plugin-runtime; design D9: an
/// update "must be signed by the pinned key or by a new key with a rotation
/// statement signed by the pinned key").
///
/// **Format.** One strict JSON object (no duplicate keys, no BOM, no
/// trailing data), at most [maxRotationStatementBytes], with exactly these
/// members:
///
/// ```json
/// {
///   "statement": {
///     "type": "golpo-key-rotation",
///     "version": 1,
///     "pluginId": "org.example.plugin",
///     "fromKeyId": "ed25519:<old key>",
///     "toKeyId": "ed25519:<new key>",
///     "sequence": 1,
///     "notAfter": "2027-12-31T00:00:00Z"
///   },
///   "alg": "ed25519",
///   "sig": "<86 base64url characters>"
/// }
/// ```
///
/// * `statement` holds exactly the members above; `notAfter` is the only
///   optional one. `sequence` is an integer from 1 to [maxRotationSequence];
///   `notAfter` is UTC in exactly the form `YYYY-MM-DDTHH:MM:SSZ`.
/// * `sig` is the Ed25519 signature by `fromKeyId` over
///   [rotationSignaturePrefix] followed by the RFC 8785 canonical form of
///   `statement` (UTF-8). The prefix separates the domains: no manifest
///   signature (whose message is canonical JSON and so starts with `{`) can
///   ever be a valid rotation signature, and the other way round.
///
/// **Validity** (checked by [verifyRotationChain] against a pin; every rule
/// has its own [RotationFailure]):
///
/// * the chain has 1 to [maxRotationChainLength] statements, in order;
/// * the pin is a key pin (an unsigned pin has no key that could sign a
///   rotation: unsigned to signed is a full re-consent, never a rotation);
/// * every statement names the plugin id of the pin;
/// * the first statement is from the pinned key, each later one from the
///   previous statement's new key, and the last one names the package's
///   signing key (each new key proves possession by signing the next
///   statement or, for the last one, the package);
/// * no statement rotates a key to itself, and no new key is the pinned key,
///   a key earlier in the chain or a key the plugin's pin retired before
///   (no loops, so a retired and possibly compromised key never returns);
/// * sequences are exactly pin sequence + 1, + 2, ...: a statement already
///   applied (sequence at or below the pin's) is a replay, any other gap is
///   refused, so a pin never moves back;
/// * a statement with `notAfter` is refused after that instant;
/// * no key in the chain is revoked (a compromised key must not hand the
///   plugin to a key of the attacker's choosing);
/// * every signature verifies under the strict Ed25519 rules.
///
/// Where a package carries its statements (an archive entry, a file beside
/// an unpacked manifest) is decided by the installer (tasks 5.4 and 5.6);
/// this library takes their bytes.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../install/ed25519_strict.dart';
import '../install/publisher_keys.dart';
import '../install/signature_file.dart';

/// The `type` member of a statement.
const rotationStatementType = 'golpo-key-rotation';

/// The only supported statement `version`.
const rotationStatementVersion = 1;

/// Bytes signed before the canonical statement (domain separation).
const rotationSignaturePrefix = 'golpo-key-rotation-v1\n';

/// Largest accepted statement file.
const maxRotationStatementBytes = 4 * 1024;

/// Most statements one package may chain.
const maxRotationChainLength = 8;

/// Largest accepted `sequence`.
const maxRotationSequence = 0x7fffffff;

/// Most keys a pin remembers as retired; a pin with this many cannot rotate
/// again (the plugin must be removed and installed afresh).
const maxRetiredKeys = 64;

final _notAfterPattern = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$',
);

/// Answers whether a key id is revoked (the revocation list, tasks 5.3 and
/// 5.7). The default knows no revocation.
typedef KeyRevocationCheck = bool Function(String keyId);

bool noKeyRevoked(String keyId) => false;

/// A well-formed rotation statement. Being well-formed says nothing about
/// whether its signature verifies or whether it applies to a pin.
final class RotationStatement {
  RotationStatement._(
    this.pluginId,
    this.fromKey,
    this.toKey,
    this.sequence,
    this.notAfter,
    this._signature,
    this._signedMessage,
  );

  /// The plugin whose pin the statement moves.
  final String pluginId;

  /// The key that signs the statement and hands over the plugin.
  final PublisherKey fromKey;

  /// The key the plugin is handed to.
  final PublisherKey toKey;

  /// Position of the statement in the plugin's rotation history (1 for the
  /// first rotation of a pin).
  final int sequence;

  /// The statement is void after this instant (UTC), when given.
  final DateTime? notAfter;

  final Uint8List _signature;
  final Uint8List _signedMessage;

  /// A copy of the bytes the signature covers.
  Uint8List get signedMessage => Uint8List.fromList(_signedMessage);

  /// Parses [bytes] strictly. Throws [RotationStatementFormatException] on
  /// any deviation from the format.
  static RotationStatement parse(List<int> bytes) {
    final Object? json;
    try {
      json = decodeStrictJson(
        bytes,
        maxBytes: maxRotationStatementBytes,
        maxDepth: 2,
      );
    } on StrictJsonException {
      throw const RotationStatementFormatException(
        'the statement file is not strict JSON',
      );
    }
    if (json is! Map<String, Object?> ||
        json.length != 3 ||
        json['alg'] != signatureAlgorithm ||
        json['sig'] is! String ||
        json['statement'] is! Map<String, Object?>) {
      throw const RotationStatementFormatException(
        'the statement file must hold exactly statement, alg ed25519 and sig',
      );
    }
    final signature = decodeBase64UrlUnpadded(
      json['sig']! as String,
      ed25519SignatureLength,
    );
    if (signature == null) {
      throw const RotationStatementFormatException(
        'sig is not a canonical unpadded base64url Ed25519 signature',
      );
    }
    final body = json['statement']! as Map<String, Object?>;
    const required = {
      'type',
      'version',
      'pluginId',
      'fromKeyId',
      'toKeyId',
      'sequence',
    };
    final extra = body.keys.toSet()
      ..removeAll(required)
      ..remove('notAfter');
    if (extra.isNotEmpty || !body.keys.toSet().containsAll(required)) {
      throw const RotationStatementFormatException(
        'the statement must hold exactly type, version, pluginId, fromKeyId, '
        'toKeyId, sequence and optionally notAfter',
      );
    }
    final version = body['version'];
    if (body['type'] != rotationStatementType ||
        version is! int ||
        version != rotationStatementVersion) {
      throw const RotationStatementFormatException(
        'unsupported statement type or version',
      );
    }
    final pluginId = body['pluginId'];
    if (pluginId is! String || identityErrors(id: pluginId).isNotEmpty) {
      throw const RotationStatementFormatException(
        'pluginId is not a valid plugin id',
      );
    }
    final fromId = body['fromKeyId'];
    final toId = body['toKeyId'];
    final fromKey = fromId is String ? PublisherKey.fromKeyId(fromId) : null;
    final toKey = toId is String ? PublisherKey.fromKeyId(toId) : null;
    if (fromKey == null || toKey == null) {
      throw const RotationStatementFormatException(
        'fromKeyId and toKeyId must be key ids of acceptable Ed25519 keys',
      );
    }
    final sequence = body['sequence'];
    if (sequence is! int || sequence < 1 || sequence > maxRotationSequence) {
      throw const RotationStatementFormatException(
        'sequence must be an integer from 1 to $maxRotationSequence',
      );
    }
    DateTime? notAfter;
    if (body.containsKey('notAfter')) {
      notAfter = _parseInstant(body['notAfter']);
      if (notAfter == null) {
        throw const RotationStatementFormatException(
          'notAfter must be a UTC time as YYYY-MM-DDTHH:MM:SSZ',
        );
      }
    }
    final Uint8List canonical;
    try {
      canonical = canonicalJson(body);
    } on CanonicalJsonException {
      throw const RotationStatementFormatException(
        'the statement has no canonical form',
      );
    }
    return RotationStatement._(
      pluginId,
      fromKey,
      toKey,
      sequence,
      notAfter,
      signature,
      Uint8List.fromList([
        ...utf8.encode(rotationSignaturePrefix),
        ...canonical,
      ]),
    );
  }

  /// The statement object of a rotation (for signing tools and tests).
  static Map<String, Object?> body({
    required String pluginId,
    required String fromKeyId,
    required String toKeyId,
    required int sequence,
    DateTime? notAfter,
  }) => {
    'type': rotationStatementType,
    'version': rotationStatementVersion,
    'pluginId': pluginId,
    'fromKeyId': fromKeyId,
    'toKeyId': toKeyId,
    'sequence': sequence,
    if (notAfter != null) 'notAfter': formatRotationInstant(notAfter),
  };

  /// The bytes a signer signs for [body].
  static Uint8List messageToSign(Map<String, Object?> body) =>
      Uint8List.fromList([
        ...utf8.encode(rotationSignaturePrefix),
        ...canonicalJson(body),
      ]);

  /// A statement file for [body] signed with [signature].
  static Uint8List encode(Map<String, Object?> body, List<int> signature) =>
      utf8.encode(
        jsonEncode({
          'statement': body,
          'alg': signatureAlgorithm,
          'sig': encodeBase64UrlUnpadded(signature),
        }),
      );

  /// Whether the signature verifies under [fromKey] (strict Ed25519).
  Future<bool> verifySignature() => verifyEd25519Strict(
    message: _signedMessage,
    signature: _signature,
    publicKey: fromKey.publicKey,
  );

  @override
  String toString() =>
      'RotationStatement($pluginId #$sequence ${fromKey.keyId} -> '
      '${toKey.keyId})';
}

/// [instant] in the `notAfter` form (UTC, whole seconds).
String formatRotationInstant(DateTime instant) {
  final u = instant.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
      'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}Z';
}

DateTime? _parseInstant(Object? value) {
  if (value is! String || !_notAfterPattern.hasMatch(value)) return null;
  final DateTime parsed;
  try {
    parsed = DateTime.parse(value);
  } on FormatException {
    return null;
  }
  // DateTime.parse rolls over impossible dates (Feb 30): only the one
  // spelling of a real instant is accepted.
  return formatRotationInstant(parsed) == value ? parsed : null;
}

/// Why a rotation chain does not move a pin.
enum RotationFailure {
  /// A statement file does not follow the format.
  malformed,

  /// More than [maxRotationChainLength] statements.
  chainTooLong,

  /// The pin is an unsigned pin: there is no key that could sign a rotation.
  unsignedPin,

  /// A statement names another plugin id.
  wrongPlugin,

  /// The first statement is not from the pinned key, or a later one is not
  /// from the previous statement's new key.
  notFromPinnedKey,

  /// A statement rotates a key to itself.
  selfReferential,

  /// A new key is the pinned key, an earlier key of the chain or a key the
  /// pin retired before.
  loop,

  /// A statement's sequence is at or below the pin's: it was applied
  /// already (or belongs to an older history).
  replayed,

  /// A statement's sequence is not the next one.
  sequenceGap,

  /// A statement is past its `notAfter`.
  expired,

  /// A key in the chain (or the pinned key) is revoked.
  revokedKey,

  /// A signature does not verify.
  badSignature,

  /// The last new key is not the key that signed the package.
  doesNotReachSigner,

  /// The pin already retired [maxRetiredKeys] keys.
  tooManyRotations,
}

/// The result of checking a rotation chain against a pin.
sealed class RotationCheck {
  const RotationCheck();
}

/// The chain is valid: the pin may move to [newKey] at [sequence], retiring
/// [retiredKeyIds] (the pinned key and every intermediate key).
final class RotationVerified extends RotationCheck {
  RotationVerified._(this.newKey, this.sequence, List<String> retired)
    : retiredKeyIds = List.unmodifiable(retired);

  final PublisherKey newKey;
  final int sequence;
  final List<String> retiredKeyIds;
}

/// The chain does not apply; [failure] says why.
final class RotationRejected extends RotationCheck {
  const RotationRejected(this.failure);

  final RotationFailure failure;

  @override
  String toString() => 'RotationRejected(${failure.name})';
}

/// Checks [statementFiles] (raw bytes, in chain order) as a rotation of the
/// pin of [pluginId] from [pinnedKey] (null: unsigned pin) at
/// [pinnedSequence], with [retiredKeyIds] retired before, to [signer], the
/// key that signed the package. [now] decides `notAfter`.
///
/// Structural rules are checked for the whole chain before any signature is
/// verified, so a long hostile chain costs at most
/// [maxRotationChainLength] verifications.
Future<RotationCheck> verifyRotationChain({
  required String pluginId,
  required PublisherKey? pinnedKey,
  required int pinnedSequence,
  required List<String> retiredKeyIds,
  required PublisherKey signer,
  required List<List<int>> statementFiles,
  required DateTime now,
  KeyRevocationCheck isRevoked = noKeyRevoked,
}) async {
  if (pinnedKey == null) {
    return const RotationRejected(RotationFailure.unsignedPin);
  }
  if (statementFiles.isEmpty) {
    return const RotationRejected(RotationFailure.notFromPinnedKey);
  }
  if (statementFiles.length > maxRotationChainLength) {
    return const RotationRejected(RotationFailure.chainTooLong);
  }
  final chain = <RotationStatement>[];
  for (final bytes in statementFiles) {
    try {
      chain.add(RotationStatement.parse(bytes));
    } on RotationStatementFormatException {
      return const RotationRejected(RotationFailure.malformed);
    }
  }
  if (retiredKeyIds.length + chain.length > maxRetiredKeys) {
    return const RotationRejected(RotationFailure.tooManyRotations);
  }
  if (isRevoked(pinnedKey.keyId)) {
    return const RotationRejected(RotationFailure.revokedKey);
  }

  final seen = <String>{pinnedKey.keyId, ...retiredKeyIds};
  var current = pinnedKey;
  var expected = pinnedSequence + 1;
  for (final s in chain) {
    if (s.pluginId != pluginId) {
      return const RotationRejected(RotationFailure.wrongPlugin);
    }
    if (s.fromKey != current) {
      return const RotationRejected(RotationFailure.notFromPinnedKey);
    }
    if (s.toKey == s.fromKey) {
      return const RotationRejected(RotationFailure.selfReferential);
    }
    if (seen.contains(s.toKey.keyId)) {
      return const RotationRejected(RotationFailure.loop);
    }
    if (s.sequence <= pinnedSequence) {
      return const RotationRejected(RotationFailure.replayed);
    }
    if (s.sequence != expected) {
      return const RotationRejected(RotationFailure.sequenceGap);
    }
    final notAfter = s.notAfter;
    if (notAfter != null && now.toUtc().isAfter(notAfter)) {
      return const RotationRejected(RotationFailure.expired);
    }
    if (isRevoked(s.toKey.keyId)) {
      return const RotationRejected(RotationFailure.revokedKey);
    }
    seen.add(s.toKey.keyId);
    current = s.toKey;
    expected++;
  }
  if (current != signer) {
    return const RotationRejected(RotationFailure.doesNotReachSigner);
  }
  for (final s in chain) {
    if (!await s.verifySignature()) {
      return const RotationRejected(RotationFailure.badSignature);
    }
  }
  return RotationVerified._(signer, chain.last.sequence, [
    pinnedKey.keyId,
    for (final s in chain.take(chain.length - 1)) s.toKey.keyId,
  ]);
}

/// A rotation statement file that does not follow the format. [reason] is
/// fixed text, never content from the file.
final class RotationStatementFormatException implements Exception {
  const RotationStatementFormatException(this.reason);

  final String reason;

  @override
  String toString() => 'RotationStatementFormatException: $reason';
}
