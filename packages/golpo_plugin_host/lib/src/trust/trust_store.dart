/// Per-plugin key pinning (trust on first use) and the trust store (task 5.2
/// of add-plugin-runtime; design D9 and D14; plugin-management spec,
/// "Installing a plugin id that is already installed", "Trust levels",
/// "Updates with permission re-consent", "Updates for plugins installed from
/// a link").
///
/// **Pins.** The first install of a plugin id pins its signer: the key id,
/// or the explicit unsigned pin. Every later package with that id, from any
/// source, is compared with the pin by [comparePin]:
///
/// | pin           | package                         | decision                  |
/// |---------------|---------------------------------|---------------------------|
/// | none          | any                             | [NewPin]                  |
/// | key K         | signed by K                     | [SamePublisher]           |
/// | key K         | signed by K2, valid rotation    | [RotatedPublisher]        |
/// | key K (first-party) | first-party key K2        | [FirstPartySuccessor]     |
/// | key K         | signed by K2, otherwise         | [DifferentPublisher]      |
/// | key K         | unsigned                        | [UnsignedReplacingSigned] |
/// | unsigned      | unsigned                        | [UnsignedReconsent]       |
/// | unsigned      | signed by K                     | [SignedReplacingUnsigned] |
/// | any           | signer (or pinned key, kept) revoked | [RevokedPublisher]   |
///
/// [PinAccepted] decisions may go ahead (after the consent they ask for);
/// [PinRefused] ones must not. Version (downgrade) and permission checks are
/// the update path's (task 5.6), not the trust store's.
///
/// * [FirstPartySuccessor] is how an app release replaces the first-party
///   key (design D9): a plugin whose pin was made while its key was
///   first-party accepts a package signed by a key the current app ships as
///   first-party. Only the app binary decides what is first-party, so this
///   gives an attacker nothing the first-party key would not.
/// * An unsigned pin has no key, so any update of it is a fresh unverified
///   install with full consent (D14), and a signed package replacing it is
///   too: [UnsignedReconsent] and [SignedReplacingUnsigned] both have
///   [PinAccepted.requiresFullConsent]. An unsigned pin is never rotated.
///
/// **Storage.** Pins live in `plugin_key_pins` (library feature `plugin`,
/// version 3), one row per plugin id. They survive disabling and updating a
/// plugin; [TrustStore.removePin] deletes the row when the plugin is removed
/// (spec, "Removal with data wipe": a removed plugin is not installed, so a
/// later package with its id is a fresh install with full consent, never an
/// update that inherits anything).
///
/// **Atomicity.** A decision records the pin revision it was made against;
/// [TrustStore.commit] writes only if the row still has that revision, in
/// one transaction. Of two concurrent installs of the same id, exactly one
/// commits; the other gets [PinConflictException] and must start over.
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../install/package_verifier.dart';
import '../install/publisher_keys.dart';
import '../policy.dart';
import 'first_party_keys.dart';
import 'key_rotation.dart';

/// A plugin's pin, as stored.
final class KeyPin {
  KeyPin({
    required this.pluginId,
    required this.key,
    required this.trust,
    required this.sequence,
    required List<String> retiredKeyIds,
    required this.revision,
  }) : retiredKeyIds = List.unmodifiable(retiredKeyIds);

  final String pluginId;

  /// The pinned key; null for the unsigned pin.
  final PublisherKey? key;

  /// The trust level the pinned signer had when the pin was last written.
  final TrustLevel trust;

  /// The sequence of the last rotation applied (0: never rotated).
  final int sequence;

  /// Keys this plugin was pinned to before; none may be pinned again.
  final List<String> retiredKeyIds;

  /// Incremented by every write; what check-and-set compares.
  final int revision;

  /// Whether this is the unsigned pin.
  bool get isUnsigned => key == null;

  @override
  String toString() =>
      'KeyPin($pluginId, ${key?.keyId ?? 'unsigned'}, ${trust.name}, '
      '#$sequence, r$revision)';
}

/// The outcome of comparing a package's signer with a plugin's pin.
sealed class PinDecision {
  PinDecision._(this.pluginId, this.signer, this.trust, this.pin);

  final String pluginId;

  /// The key that signed the package; null when unsigned.
  final PublisherKey? signer;

  /// The package's trust level (from the first-party keys).
  final TrustLevel trust;

  /// The pin the decision was made against; null when there was none.
  final KeyPin? pin;
}

/// The package may be installed; [TrustStore.commit] writes the new pin.
sealed class PinAccepted extends PinDecision {
  PinAccepted._(
    super.pluginId,
    super.signer,
    super.trust,
    super.pin, {
    required this.nextSequence,
    required List<String> nextRetired,
  }) : nextRetiredKeyIds = List.unmodifiable(nextRetired),
       super._();

  /// The rotation sequence the pin has after commit.
  final int nextSequence;

  /// The retired keys the pin has after commit.
  final List<String> nextRetiredKeyIds;

  /// Whether this replaces an installed plugin (false only for [NewPin]).
  bool get isUpdate => pin != null;

  /// Whether the user must see the full consent screen with the unverified
  /// warning (as for a new install) rather than only the permission changes.
  bool get requiresFullConsent;
}

/// No pin for the id: a fresh install, which pins the signer (or unsigned).
final class NewPin extends PinAccepted {
  NewPin._(String pluginId, PublisherKey? signer, TrustLevel trust)
    : super._(pluginId, signer, trust, null, nextSequence: 0, nextRetired: []);

  @override
  bool get requiresFullConsent => true;
}

/// Signed by the pinned key.
final class SamePublisher extends PinAccepted {
  SamePublisher._(
    super.pluginId,
    PublisherKey super.signer,
    super.trust,
    KeyPin super.pin,
  ) : super._(nextSequence: pin.sequence, nextRetired: pin.retiredKeyIds);

  @override
  bool get requiresFullConsent => false;
}

/// Signed by a new key that a valid rotation chain from the pinned key
/// names.
final class RotatedPublisher extends PinAccepted {
  RotatedPublisher._(
    super.pluginId,
    PublisherKey super.signer,
    super.trust,
    KeyPin super.pin,
    RotationVerified rotation,
  ) : super._(
        nextSequence: rotation.sequence,
        nextRetired: [...pin.retiredKeyIds, ...rotation.retiredKeyIds],
      );

  @override
  bool get requiresFullConsent => false;
}

/// The pinned key was first-party when pinned, and the package is signed by
/// a different key the app now ships as first-party (first-party key
/// replaced by an app release).
final class FirstPartySuccessor extends PinAccepted {
  FirstPartySuccessor._(String pluginId, PublisherKey signer, KeyPin pin)
    : super._(
        pluginId,
        signer,
        TrustLevel.firstParty,
        pin,
        nextSequence: pin.sequence,
        nextRetired: [...pin.retiredKeyIds, pin.key!.keyId],
      );

  @override
  bool get requiresFullConsent => false;
}

/// Unsigned over the unsigned pin: Golpo cannot confirm the author, so the
/// full consent screen is shown again with the same-author warning, and the
/// installed plugin's data is kept only after that consent (D14).
final class UnsignedReconsent extends PinAccepted {
  UnsignedReconsent._(String pluginId, KeyPin pin)
    : super._(
        pluginId,
        null,
        TrustLevel.unverified,
        pin,
        nextSequence: 0,
        nextRetired: pin.retiredKeyIds,
      );

  @override
  bool get requiresFullConsent => true;
}

/// Signed over the unsigned pin: nothing ties the key to the unsigned
/// author, so full consent as for a new install; commit pins the key.
final class SignedReplacingUnsigned extends PinAccepted {
  SignedReplacingUnsigned._(
    super.pluginId,
    PublisherKey super.signer,
    super.trust,
    KeyPin super.pin,
  ) : super._(nextSequence: 0, nextRetired: pin.retiredKeyIds);

  @override
  bool get requiresFullConsent => true;
}

/// The package must not be installed; the installed plugin and its data
/// stay as they are.
sealed class PinRefused extends PinDecision {
  PinRefused._(super.pluginId, super.signer, super.trust, super.pin)
    : super._();
}

/// An unsigned package for an id pinned to a key. Spec texts: "This plugin
/// is already installed from a different publisher" (same-id install),
/// "This update is not signed by the plugin's publisher" (update check).
final class UnsignedReplacingSigned extends PinRefused {
  UnsignedReplacingSigned._(String pluginId, KeyPin pin)
    : super._(pluginId, null, TrustLevel.unverified, pin);
}

/// Signed by a key that is not the pinned one, without a valid rotation.
/// Spec text: "This update is from a different publisher".
final class DifferentPublisher extends PinRefused {
  DifferentPublisher._(
    super.pluginId,
    PublisherKey super.signer,
    super.trust,
    KeyPin super.pin,
    this.rotationFailure,
  ) : super._();

  /// Why the rotation statements offered did not apply; null when none were
  /// offered. For logs, not for the user.
  final RotationFailure? rotationFailure;
}

/// The signer is revoked, or the package is signed by the pinned key and
/// that key is revoked.
final class RevokedPublisher extends PinRefused {
  RevokedPublisher._(
    super.pluginId,
    PublisherKey super.signer,
    super.trust,
    super.pin,
  ) : super._();
}

/// Compares a package of [pluginId] signed by [signer] (null: unsigned) at
/// trust [trust] with [pin] (null: not installed). [rotation] is the result
/// of [verifyRotationChain] for the statements the package offered, null
/// when it offered none. Pure: no I/O, no clock.
PinDecision comparePin({
  required String pluginId,
  required KeyPin? pin,
  required PublisherKey? signer,
  required TrustLevel trust,
  RotationCheck? rotation,
  KeyRevocationCheck isRevoked = noKeyRevoked,
}) {
  if (signer == null && trust != TrustLevel.unverified) {
    throw ArgumentError.value(
      trust,
      'trust',
      'an unsigned package is unverified',
    );
  }
  if (pin != null && pin.pluginId != pluginId) {
    throw ArgumentError.value(pin.pluginId, 'pin', 'pin of another plugin');
  }
  if (signer != null && isRevoked(signer.keyId)) {
    return RevokedPublisher._(pluginId, signer, trust, pin);
  }
  if (pin == null) return NewPin._(pluginId, signer, trust);

  final pinned = pin.key;
  if (pinned == null) {
    return signer == null
        ? UnsignedReconsent._(pluginId, pin)
        : SignedReplacingUnsigned._(pluginId, signer, trust, pin);
  }
  if (signer == null) return UnsignedReplacingSigned._(pluginId, pin);
  if (signer == pinned) return SamePublisher._(pluginId, signer, trust, pin);

  if (rotation is RotationVerified && rotation.newKey == signer) {
    return RotatedPublisher._(pluginId, signer, trust, pin, rotation);
  }
  if (pin.trust == TrustLevel.firstParty &&
      trust == TrustLevel.firstParty &&
      !pin.retiredKeyIds.contains(signer.keyId)) {
    return FirstPartySuccessor._(pluginId, signer, pin);
  }
  return DifferentPublisher._(pluginId, signer, trust, pin, switch (rotation) {
    null => null,
    RotationRejected(:final failure) => failure,
    // A verified rotation to a key other than the signer cannot come from
    // verifyRotationChain; treat it as not reaching the signer.
    RotationVerified() => RotationFailure.doesNotReachSigner,
  });
}

/// The `plugin_key_pins` table: created by step `plugin_m0003_key_pins`
/// (feature version 3) of `pluginLibraryFeature`.
const String keyPinsTable = 'plugin_key_pins';

/// The SQL of the pins table (used by the library feature's step).
const String createKeyPinsTableSql =
    'CREATE TABLE plugin_key_pins ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    "kind TEXT NOT NULL CHECK (kind IN ('key', 'unsigned')), "
    'key_id TEXT, '
    "trust TEXT NOT NULL CHECK (trust IN ('first-party', 'unverified')), "
    'sequence INTEGER NOT NULL CHECK (sequence >= 0), '
    'retired_key_ids TEXT NOT NULL, '
    'revision INTEGER NOT NULL CHECK (revision >= 1), '
    'updated_at_us INTEGER NOT NULL, '
    "CHECK ((kind = 'key' AND key_id IS NOT NULL) OR "
    "(kind = 'unsigned' AND key_id IS NULL AND trust = 'unverified' "
    'AND sequence = 0))'
    ') WITHOUT ROWID';

/// The trust store: the first-party keys, and the pins in the library
/// database (feature `plugin` at version 3 or later).
final class TrustStore {
  TrustStore(
    this._db, {
    required this.firstParty,
    DateTime Function()? clock,
    KeyRevocationCheck? isRevoked,
  }) : _clock = clock ?? DateTime.now,
       _isRevoked = isRevoked ?? noKeyRevoked;

  final LibraryDatabase _db;

  /// The shipped first-party keys.
  final FirstPartyKeys firstParty;

  final DateTime Function() _clock;
  final KeyRevocationCheck _isRevoked;

  /// The trust level of a package signed by [signer] (null: unsigned).
  TrustLevel classify(PublisherKey? signer) =>
      classifyTrust(signer, firstParty);

  /// The pin of [pluginId], or null. Throws [TrustStoreCorruptionException]
  /// when the stored row is not a valid pin (fail closed).
  Future<KeyPin?> pinFor(String pluginId) async {
    _checkId(pluginId);
    final rows = await _db
        .customSelect(
          'SELECT * FROM plugin_key_pins WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    return rows.isEmpty ? null : _pinOf(pluginId, rows.single.data);
  }

  /// Compares a verified [package] with its id's pin. [rotationStatements]
  /// are the raw statement files the package carries, in chain order; they
  /// are only looked at when the package is signed by a key other than the
  /// pinned one.
  Future<PinDecision> evaluatePackage(
    VerifiedPackage package, {
    List<List<int>> rotationStatements = const [],
  }) => evaluate(
    pluginId: package.manifest.id,
    signer: package.trust.publisherKey,
    rotationStatements: rotationStatements,
  );

  /// Compares a package of [pluginId] signed by [signer] (null: unsigned)
  /// with the pin. The trust level is derived from [firstParty] here, never
  /// taken from the caller.
  Future<PinDecision> evaluate({
    required String pluginId,
    required PublisherKey? signer,
    List<List<int>> rotationStatements = const [],
  }) async {
    final pin = await pinFor(pluginId);
    final pinned = pin?.key;
    RotationCheck? rotation;
    if (pin != null &&
        signer != null &&
        pinned != signer &&
        rotationStatements.isNotEmpty) {
      rotation = await verifyRotationChain(
        pluginId: pluginId,
        pinnedKey: pinned,
        pinnedSequence: pin.sequence,
        retiredKeyIds: pin.retiredKeyIds,
        signer: signer,
        statementFiles: rotationStatements,
        now: _clock(),
        isRevoked: _isRevoked,
      );
    }
    return comparePin(
      pluginId: pluginId,
      pin: pin,
      signer: signer,
      trust: classify(signer),
      rotation: rotation,
      isRevoked: _isRevoked,
    );
  }

  /// Writes the pin [decision] leads to, if the pin is still the one the
  /// decision was made against; otherwise throws [PinConflictException] and
  /// changes nothing. Returns the new pin.
  Future<KeyPin> commit(PinAccepted decision) async {
    final pluginId = decision.pluginId;
    _checkId(pluginId);
    final signer = decision.signer;
    // The trust is re-derived, so a decision made with other first-party
    // keys cannot record a key as first-party.
    final trust = classify(signer);
    if (trust != decision.trust) {
      throw PinConflictException(pluginId);
    }
    return _db.transaction(() async {
      final rows = await _db
          .customSelect(
            'SELECT revision FROM plugin_key_pins WHERE plugin_id = ?',
            variables: [Variable<String>(pluginId)],
          )
          .get();
      final current = rows.isEmpty ? null : rows.single.read<int>('revision');
      if (current != decision.pin?.revision) {
        throw PinConflictException(pluginId);
      }
      final revision = (current ?? 0) + 1;
      final values = [
        Variable<String>(signer == null ? 'unsigned' : 'key'),
        Variable<String>(signer?.keyId),
        Variable<String>(_trustName(trust)),
        Variable<int>(decision.nextSequence),
        Variable<String>(jsonEncode(decision.nextRetiredKeyIds)),
        Variable<int>(revision),
        Variable<int>(_clock().microsecondsSinceEpoch),
      ];
      if (current == null) {
        await _db.customInsert(
          'INSERT INTO plugin_key_pins (plugin_id, kind, key_id, trust, '
          'sequence, retired_key_ids, revision, updated_at_us) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
          variables: [Variable<String>(pluginId), ...values],
          updates: const {},
        );
      } else {
        await _db.customUpdate(
          'UPDATE plugin_key_pins SET kind = ?, key_id = ?, trust = ?, '
          'sequence = ?, retired_key_ids = ?, revision = ?, '
          'updated_at_us = ? WHERE plugin_id = ? AND revision = ?',
          variables: [
            ...values,
            Variable<String>(pluginId),
            Variable<int>(current),
          ],
          updates: const {},
        );
      }
      return KeyPin(
        pluginId: pluginId,
        key: signer,
        trust: trust,
        sequence: decision.nextSequence,
        retiredKeyIds: decision.nextRetiredKeyIds,
        revision: revision,
      );
    });
  }

  /// Deletes the pin of [pluginId] (plugin removal, task 5.9). Returns
  /// whether there was one.
  Future<bool> removePin(String pluginId) async {
    _checkId(pluginId);
    final n = await _db.customUpdate(
      'DELETE FROM plugin_key_pins WHERE plugin_id = ?',
      variables: [Variable<String>(pluginId)],
      updates: const {},
      updateKind: UpdateKind.delete,
    );
    return n > 0;
  }
}

void _checkId(String pluginId) {
  if (identityErrors(id: pluginId).isNotEmpty) {
    throw ArgumentError.value(pluginId, 'pluginId', 'not a valid plugin id');
  }
}

String _trustName(TrustLevel level) => switch (level) {
  TrustLevel.firstParty => 'first-party',
  TrustLevel.unverified => 'unverified',
};

KeyPin _pinOf(String pluginId, Map<String, Object?> row) {
  Never corrupt() => throw TrustStoreCorruptionException(pluginId);
  final kind = row['kind'];
  final keyId = row['key_id'];
  final trustText = row['trust'];
  final sequence = row['sequence'];
  final revision = row['revision'];
  final retiredText = row['retired_key_ids'];
  if (sequence is! int || sequence < 0 || revision is! int || revision < 1) {
    corrupt();
  }
  final trust = switch (trustText) {
    'first-party' => TrustLevel.firstParty,
    'unverified' => TrustLevel.unverified,
    _ => corrupt(),
  };
  final PublisherKey? key;
  switch ((kind, keyId)) {
    case ('key', final String id):
      key = PublisherKey.fromKeyId(id) ?? corrupt();
    case ('unsigned', null):
      if (trust != TrustLevel.unverified || sequence != 0) corrupt();
      key = null;
    default:
      corrupt();
  }
  if (retiredText is! String) corrupt();
  final Object? retired;
  try {
    retired = jsonDecode(retiredText);
  } on FormatException {
    corrupt();
  }
  if (retired is! List<Object?> ||
      retired.length > maxRetiredKeys ||
      retired.any((r) => r is! String || PublisherKey.fromKeyId(r) == null)) {
    corrupt();
  }
  return KeyPin(
    pluginId: pluginId,
    key: key,
    trust: trust,
    sequence: sequence,
    retiredKeyIds: retired.cast<String>(),
    revision: revision,
  );
}

/// The pin changed between a decision and its commit (another install of
/// the same id committed first). Nothing was written; evaluate again.
final class PinConflictException implements Exception {
  const PinConflictException(this.pluginId);

  final String pluginId;

  @override
  String toString() => 'PinConflictException: the pin of $pluginId changed';
}

/// A stored pin is not valid. The trust store refuses to decide on it.
final class TrustStoreCorruptionException implements Exception {
  const TrustStoreCorruptionException(this.pluginId);

  final String pluginId;

  @override
  String toString() =>
      'TrustStoreCorruptionException: the pin of $pluginId is invalid';
}
