/// The revocation-list loader: signature check, rollback protection and the
/// last verified ("last-good") list (task 5.3 of add-plugin-runtime; design
/// D9 "Revocation (v1)", D18; plugin-management spec, "Revocation",
/// scenarios "Revocation status survives offline" and "Tampered revocation
/// list").
///
/// **Loading** ([RevocationService.load], once at launch, with the bytes of
/// the shipped asset or null when it is missing):
///
/// 1. The shipped list is parsed strictly and verified against the shipped
///    first-party keys (`RevocationList.verify`).
/// 2. In one transaction the stored last-good list is read and compared:
///    * no last-good, or a higher sequence: the shipped list is accepted and
///      stored as the new last-good;
///    * the same sequence and the same content (digest of the signed
///      message): accepted, nothing written;
///    * the same sequence with other content:
///      [RevocationListFailure.sequenceReused];
///    * a lower sequence (an app downgrade ships an older list):
///      [RevocationListFailure.rollback];
///    * a shipped list signed by a key the last-good list revokes:
///      [RevocationListFailure.revokedSigner].
/// 3. On any failure the last-good list stays in force and every failure is
///    reported in [RevocationLoadResult.failures] for the app log.
///
/// **No last-good and no valid shipped list.** The state is *unavailable*
/// and every query answers [RevocationUnknown], which [RevocationVerdict.blocks]
/// like a revocation (fail closed): the host cannot show that any plugin or
/// key is not revoked, so it loads none and installs none until a verified
/// list is available. Running with an empty list instead would let a
/// tampered or mis-signed release run every plugin it was meant to stop.
/// The shipped list is checked against the shipped keys by a test (a
/// release whose list does not verify fails CI), so in practice this state
/// means the app files were altered; [RevocationUnknown] is distinct from
/// [Revoked] so the app can say so instead of "Disabled by Golpo". Before
/// the first [RevocationService.load] the state is unavailable too.
///
/// **Storage.** The last-good list lives in `plugin_revocation_state`
/// (library feature `plugin`, version `pluginRevocationVersion`): one row holding the accepted
/// file's bytes, its sequence and digest. It is written in the same
/// transaction that read and compared the previous row, so it moves only
/// forward. A stored row whose bytes do not parse, or whose sequence or
/// digest does not match them, is reported as
/// [RevocationListFailure.storedStateCorrupt] and ignored (a valid shipped
/// list then replaces it). The stored signature is not checked again: it
/// was checked against the first-party keys of the release that stored it,
/// and a later release may ship other keys (a replaced first-party key)
/// while the old revocations must keep holding offline. The database is the
/// app's private storage; whoever can write it can also delete the plugin
/// rows themselves.
///
/// **Lookups** take constant work per query (hash maps). Nothing here
/// disables a plugin: task 5.7 reacts to [RevocationService.changes] and
/// applies the verdicts. [RevocationService.isKeyRevoked] is the
/// `KeyRevocationCheck` the `TrustStore` takes.
library;

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import 'first_party_keys.dart';
import 'revocation_list.dart';

/// The `plugin_revocation_state` table: created by step
/// `pluginRevocationStepName` (feature version `pluginRevocationVersion`) of
/// `pluginLibraryFeature`.
const String revocationStateTable = 'plugin_revocation_state';

/// The SQL of the last-good table (used by the library feature's step).
const String createRevocationStateTableSql =
    'CREATE TABLE plugin_revocation_state ('
    'slot INTEGER NOT NULL PRIMARY KEY CHECK (slot = 1), '
    'sequence INTEGER NOT NULL CHECK (sequence >= 1), '
    'digest TEXT NOT NULL, '
    'list_bytes BLOB NOT NULL, '
    'accepted_at_us INTEGER NOT NULL'
    ') WITHOUT ROWID';

/// Why a finished build switches off a plugin with a TEST ONLY signature.
const developmentSignatureReason =
    'it was signed for development only. Remove it and install it again.';

/// Where the list in force came from.
enum RevocationSource {
  /// No verified list: everything is [RevocationUnknown].
  none,

  /// The list shipped with this app release.
  shipped,

  /// The last verified list stored by an earlier launch.
  lastGood,
}

/// The answer to a revocation query.
sealed class RevocationVerdict {
  const RevocationVerdict();

  /// Whether the plugin, package or key must not be loaded, installed or
  /// trusted: true for [Revoked] and for [RevocationUnknown].
  bool get blocks;
}

/// Not on the list in force.
final class NotRevoked extends RevocationVerdict {
  const NotRevoked();

  @override
  bool get blocks => false;
}

/// On the list in force.
final class Revoked extends RevocationVerdict {
  const Revoked(this.revocation);

  final Revocation revocation;

  /// Display-safe reason for `Disabled by Golpo: <reason>`.
  String get reason => revocation.reason;

  @override
  bool get blocks => true;

  @override
  String toString() => 'Revoked($revocation)';
}

/// No verified list is available (fail closed).
final class RevocationUnknown extends RevocationVerdict {
  const RevocationUnknown();

  @override
  bool get blocks => true;
}

/// The revocations in force: a verified list, or none (unavailable).
final class RevocationSnapshot {
  const RevocationSnapshot._(
    this.list,
    this.source, [
    this._refusedKeyIds = const {},
  ]);

  static const unavailable = RevocationSnapshot._(null, RevocationSource.none);

  /// The verified list in force; null when unavailable.
  final RevocationList? list;

  final RevocationSource source;

  /// See [RevocationService.refusedKeyIds].
  final Set<String> _refusedKeyIds;

  bool get isAvailable => list != null;

  /// [keyId] (a signing key).
  RevocationVerdict checkKey(String keyId) =>
      _verdict((l) => _keyRevocation(l, keyId));

  Revocation? _keyRevocation(RevocationList l, String keyId) =>
      _refusedKeyIds.contains(keyId)
      ? KeyRevocation(keyId, developmentSignatureReason)
      : l.keyRevocation(keyId);

  /// The package whose bundle hashes to [bundleSha256].
  RevocationVerdict checkBundle(String bundleSha256) =>
      _verdict((l) => l.packageRevocation(bundleSha256));

  /// [pluginId]: without [version] only an all-versions entry matches.
  RevocationVerdict checkPlugin(String pluginId, {SemanticVersion? version}) =>
      _verdict((l) => l.pluginRevocation(pluginId, version: version));

  /// An installed or offered package: its signer (null: unsigned), bundle
  /// hash, id and version. Key, then package, then plugin entries.
  RevocationVerdict checkPackage({
    required String pluginId,
    required SemanticVersion version,
    required String bundleSha256,
    String? signerKeyId,
  }) => _verdict(
    (l) =>
        (signerKeyId == null ? null : _keyRevocation(l, signerKeyId)) ??
        l.packageRevocation(bundleSha256) ??
        l.pluginRevocation(pluginId, version: version),
  );

  RevocationVerdict _verdict(Revocation? Function(RevocationList) find) {
    final l = list;
    if (l == null) return const RevocationUnknown();
    final hit = find(l);
    return hit == null ? const NotRevoked() : Revoked(hit);
  }

  @override
  String toString() => 'RevocationSnapshot(${source.name}, $list)';
}

/// What [RevocationService.load] did.
final class RevocationLoadResult {
  RevocationLoadResult._(
    this.snapshot,
    List<RevocationListFailure> failures, {
    required this.stored,
  }) : failures = List.unmodifiable(failures);

  /// The revocations now in force.
  final RevocationSnapshot snapshot;

  /// Everything that went wrong, in the order found; empty when the shipped
  /// list is in force without trouble. Log each one.
  final List<RevocationListFailure> failures;

  /// Whether the shipped list was stored as the new last-good list.
  final bool stored;

  @override
  String toString() =>
      'RevocationLoadResult($snapshot, failures: '
      '${failures.map((f) => f.name).join(', ')}, stored: $stored)';
}

/// Loads the shipped list, keeps the last-good one, and answers queries.
final class RevocationService {
  RevocationService(
    this._db, {
    required this.firstParty,
    this.refusedKeyIds = isProductBuild ? testOnlyKeyIds : const {},
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LibraryDatabase _db;

  /// The shipped first-party keys: the only keys that may sign a list.
  final FirstPartyKeys firstParty;

  /// Keys that count as revoked whatever the list says: in a product build the
  /// TEST ONLY keys, whose private halves are public. A development build
  /// accepts one of them ([FirstPartyKeys.ofApp]), so a finished app that is
  /// installed over one can find a plugin with such a signature.
  final Set<String> refusedKeyIds;

  final DateTime Function() _clock;

  RevocationSnapshot _current = RevocationSnapshot.unavailable;
  final _changes = StreamController<RevocationSnapshot>.broadcast(sync: true);

  /// The revocations in force.
  RevocationSnapshot get current => _current;

  /// Emits the new snapshot whenever the list in force changes (another
  /// list, or between available and unavailable).
  Stream<RevocationSnapshot> get changes => _changes.stream;

  /// Whether [keyId] must not be trusted: revoked, or no verified list
  /// (fail closed). A `KeyRevocationCheck` for `TrustStore(isRevoked:)`;
  /// it reads the list in force at each call.
  bool isKeyRevoked(String keyId) => _current.checkKey(keyId).blocks;

  /// Whether the package whose bundle hashes to [bundleSha256] must not be
  /// installed: revoked, or no verified list (fail closed). A
  /// `PackageRevocationCheck` for `PluginInstaller(isPackageRevoked:)`.
  bool isPackageRevoked(String bundleSha256) =>
      _current.checkBundle(bundleSha256).blocks;

  /// Whether [pluginId] at [version] must not be installed: an id entry
  /// revokes it, or no verified list (fail closed). A
  /// `PluginRevocationCheck` for `PluginInstaller(isPluginRevoked:)`.
  bool isPluginRevoked(String pluginId, SemanticVersion version) =>
      _current.checkPlugin(pluginId, version: version).blocks;

  /// See [RevocationSnapshot.checkKey].
  RevocationVerdict checkKey(String keyId) => _current.checkKey(keyId);

  /// See [RevocationSnapshot.checkBundle].
  RevocationVerdict checkBundle(String bundleSha256) =>
      _current.checkBundle(bundleSha256);

  /// See [RevocationSnapshot.checkPlugin].
  RevocationVerdict checkPlugin(String pluginId, {SemanticVersion? version}) =>
      _current.checkPlugin(pluginId, version: version);

  /// See [RevocationSnapshot.checkPackage].
  RevocationVerdict checkPackage({
    required String pluginId,
    required SemanticVersion version,
    required String bundleSha256,
    String? signerKeyId,
  }) => _current.checkPackage(
    pluginId: pluginId,
    version: version,
    bundleSha256: bundleSha256,
    signerKeyId: signerKeyId,
  );

  /// Loads [shipped] (the asset's bytes; null when it could not be read)
  /// against the last-good list. Never throws for anything wrong with
  /// either list; database errors propagate.
  Future<RevocationLoadResult> load(List<int>? shipped) async {
    final failures = <RevocationListFailure>[];
    RevocationList? candidate;
    if (shipped == null) {
      failures.add(RevocationListFailure.missing);
    } else {
      try {
        candidate = RevocationList.parse(shipped);
      } on RevocationListFormatException catch (e) {
        failures.add(e.failure);
      }
      if (candidate != null) {
        final failure = await candidate.verify(firstParty);
        if (failure != null) {
          failures.add(failure);
          candidate = null;
        }
      }
    }

    final (snapshot, stored) = await _db.transaction(() async {
      final lastGood = await _readLastGood(failures);
      final shippedList = candidate;
      if (shippedList == null) {
        return (_snapshotOf(lastGood, RevocationSource.lastGood), false);
      }
      if (lastGood != null &&
          lastGood.keyRevocation(shippedList.signerKeyId) != null) {
        failures.add(RevocationListFailure.revokedSigner);
        return (_snapshotOf(lastGood, RevocationSource.lastGood), false);
      }
      if (lastGood == null || shippedList.sequence > lastGood.sequence) {
        await _store(shippedList, shipped!);
        return (_snapshotOf(shippedList, RevocationSource.shipped), true);
      }
      if (shippedList.sequence == lastGood.sequence) {
        if (shippedList.digest == lastGood.digest) {
          return (_snapshotOf(shippedList, RevocationSource.shipped), false);
        }
        failures.add(RevocationListFailure.sequenceReused);
      } else {
        failures.add(RevocationListFailure.rollback);
      }
      return (_snapshotOf(lastGood, RevocationSource.lastGood), false);
    });

    final previous = _current;
    _current = snapshot;
    if (previous.list?.digest != snapshot.list?.digest ||
        previous.isAvailable != snapshot.isAvailable) {
      _changes.add(snapshot);
    }
    return RevocationLoadResult._(snapshot, failures, stored: stored);
  }

  /// Stops [changes].
  Future<void> close() => _changes.close();

  RevocationSnapshot _snapshotOf(RevocationList? list, RevocationSource src) =>
      list == null
      ? RevocationSnapshot.unavailable
      : RevocationSnapshot._(list, src, refusedKeyIds);

  Future<RevocationList?> _readLastGood(
    List<RevocationListFailure> failures,
  ) async {
    final rows = await _db
        .customSelect(
          'SELECT sequence, digest, list_bytes FROM plugin_revocation_state '
          'WHERE slot = 1',
        )
        .get();
    if (rows.isEmpty) return null;
    final row = rows.single.data;
    final bytes = row['list_bytes'];
    RevocationList? list;
    if (bytes is Uint8List) {
      try {
        list = RevocationList.parse(bytes);
      } on RevocationListFormatException {
        list = null;
      }
    }
    if (list == null ||
        row['sequence'] != list.sequence ||
        row['digest'] != list.digest) {
      failures.add(RevocationListFailure.storedStateCorrupt);
      return null;
    }
    return list;
  }

  Future<void> _store(RevocationList list, List<int> bytes) => _db.customInsert(
    'INSERT INTO plugin_revocation_state '
    '(slot, sequence, digest, list_bytes, accepted_at_us) '
    'VALUES (1, ?, ?, ?, ?) '
    'ON CONFLICT (slot) DO UPDATE SET sequence = excluded.sequence, '
    'digest = excluded.digest, list_bytes = excluded.list_bytes, '
    'accepted_at_us = excluded.accepted_at_us',
    variables: [
      Variable<int>(list.sequence),
      Variable<String>(list.digest),
      Variable<Uint8List>(Uint8List.fromList(bytes)),
      Variable<int>(_clock().microsecondsSinceEpoch),
    ],
    updates: const {},
  );
}
