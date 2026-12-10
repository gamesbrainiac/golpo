/// Revocation locks: what makes an installed plugin "locked" (task 5.7 of
/// add-plugin-runtime; design D9 "Revocation (v1)"; plugin-management spec,
/// "Revocation").
///
/// **What is decided here.** [RevocationPolicy.evaluate] answers, for one
/// installed plugin row, whether revocation blocks it:
///
/// - [RevocationLocked]: the list in force revokes the plugin (its signer
///   key, its bundle hash, or its id and version, in that order of
///   precedence, exactly as `RevocationSnapshot.checkPackage`), or a lock
///   stored earlier still applies. The lock carries the list's reason text
///   (display-safe: the list loader validated it) and what was revoked.
/// - [RevocationUnverified]: no verified list exists at all (nothing
///   shipped verifies and nothing was ever stored), so nothing can be said
///   about any plugin. This blocks (a tampered or broken app must not run
///   plugins by breaking the list) but is **never persisted**: the next
///   evaluation with a verified list clears it. It is a different state
///   from a real revocation so the UI can explain it ("Golpo could not
///   verify its revocation list") and the user's plugins are not lost.
/// - null: not revoked.
///
/// **Persistence.** A real revocation is written to the `revoked_*`
/// columns of the plugin's `plugin_installs` row (feature version 8,
/// [addRevocationLockColumnsSql]) when it is first seen, so the lock holds
/// offline and on any later launch, whatever list is (or is not) available,
/// and it is deleted with the row when the plugin is removed. The lock is
/// tied to the thing that was revoked ([RevocationScope]): it applies
/// while the row still has that signer key, that bundle hash, or that
/// version. Installing something else (an update to a non-revoked bundle
/// or version, or a different signer) makes the stored lock stale; the
/// next evaluation deletes it. Nothing else clears it: in particular a
/// newer list that no longer mentions the plugin does NOT unlock it
/// (revocation is not undone silently); the user updates or reinstalls.
/// An update from a revoked key cannot happen (the installer and updater
/// refuse revoked signers), so a key lock is only left by a different
/// signer or by removal.
///
/// **Data.** Locking deletes nothing: storage, secure storage, cookies and
/// settings stay until the user removes the plugin. A locked plugin is
/// never loaded, so it cannot read them.
library;

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../install/installed_plugins.dart';
import 'revocation_list.dart';
import 'revocation_service.dart';

/// What a stored or reported lock is tied to.
enum RevocationScope {
  /// The signer key id was revoked (subject: the key id).
  key,

  /// The bundle hash was revoked (subject: the bundle SHA-256).
  package,

  /// The plugin id (and the installed version) was revoked (subject: the
  /// plugin id).
  plugin,

  /// A stored lock that cannot be read back: kept locked until the plugin
  /// is removed or reinstalled (fail closed).
  unreadable,
}

/// One revocation lock of one installed plugin.
final class PluginLock {
  const PluginLock({
    required this.pluginId,
    required this.scope,
    required this.subject,
    required this.reason,
    this.version,
  });

  final String pluginId;
  final RevocationScope scope;

  /// The revoked key id, bundle hash or plugin id (see [scope]).
  final String subject;

  /// The list's reason text, display-safe.
  final String reason;

  /// The installed version that was locked (set for [RevocationScope.plugin]).
  final String? version;

  /// The text the plugin detail screen shows.
  String get message => 'Disabled by Golpo: $reason';

  /// Whether this lock still describes [row]: the row still has the signer,
  /// bundle or version that was revoked.
  bool appliesTo(InstalledPlugin row) => switch (scope) {
    RevocationScope.key => row.signerKeyId == subject,
    RevocationScope.package => row.bundleSha256 == subject,
    RevocationScope.plugin =>
      row.pluginId == subject && (version == null || row.version == version),
    RevocationScope.unreadable => true,
  };

  @override
  bool operator ==(Object other) =>
      other is PluginLock &&
      other.pluginId == pluginId &&
      other.scope == scope &&
      other.subject == subject &&
      other.reason == reason &&
      other.version == version;

  @override
  int get hashCode => Object.hash(pluginId, scope, subject, reason, version);

  @override
  String toString() => 'PluginLock($pluginId, ${scope.name}, $subject)';
}

/// What revocation says about one installed plugin (null: nothing).
sealed class RevocationBlock {
  const RevocationBlock();
}

/// The plugin is revoked: locked until updated to something not revoked, or
/// removed.
final class RevocationLocked extends RevocationBlock {
  const RevocationLocked(this.lock);
  final PluginLock lock;
}

/// No verified list exists, so nothing can be allowed. Not persisted.
final class RevocationUnverified extends RevocationBlock {
  const RevocationUnverified();
}

/// SQL of feature version 8: the lock columns on `plugin_installs`. All
/// null for an unlocked plugin (and for every row that existed before).
const List<String> addRevocationLockColumnsSql = [
  'ALTER TABLE plugin_installs ADD COLUMN revoked_scope TEXT',
  'ALTER TABLE plugin_installs ADD COLUMN revoked_subject TEXT',
  'ALTER TABLE plugin_installs ADD COLUMN revoked_reason TEXT',
  'ALTER TABLE plugin_installs ADD COLUMN revoked_version TEXT',
  'ALTER TABLE plugin_installs ADD COLUMN revoked_at_us INTEGER',
];

/// Reads and writes the lock columns of `plugin_installs`.
final class PluginLockStore {
  PluginLockStore(this._db);

  final LibraryDatabase _db;

  /// The stored lock of [pluginId], or null. A lock whose columns cannot be
  /// read back is returned as [RevocationScope.unreadable] (still locked).
  Future<PluginLock?> read(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT revoked_scope, revoked_subject, revoked_reason, '
          'revoked_version FROM plugin_installs WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    if (rows.isEmpty) return null;
    final data = rows.single.data;
    final scopeName = data['revoked_scope'];
    if (scopeName == null) return null;
    final scope = RevocationScope.values
        .where((s) => s.name == scopeName && s != RevocationScope.unreadable)
        .firstOrNull;
    final subject = data['revoked_subject'];
    final reason = data['revoked_reason'];
    final version = data['revoked_version'];
    if (scope == null ||
        subject is! String ||
        reason is! String ||
        (version != null && version is! String)) {
      return PluginLock(
        pluginId: pluginId,
        scope: RevocationScope.unreadable,
        subject: '',
        reason: 'revocation record unreadable',
      );
    }
    return PluginLock(
      pluginId: pluginId,
      scope: scope,
      subject: subject,
      reason: reason,
      version: version as String?,
    );
  }

  /// Stores [lock] on its plugin's row (no-op without a row).
  Future<void> write(PluginLock lock, {required DateTime at}) =>
      _db.customUpdate(
        'UPDATE plugin_installs SET revoked_scope = ?, revoked_subject = ?, '
        'revoked_reason = ?, revoked_version = ?, revoked_at_us = ? '
        'WHERE plugin_id = ?',
        variables: [
          Variable<String>(lock.scope.name),
          Variable<String>(lock.subject),
          Variable<String>(lock.reason),
          Variable<String>(lock.version),
          Variable<int>(at.microsecondsSinceEpoch),
          Variable<String>(lock.pluginId),
        ],
        updates: const {},
      );

  /// Deletes the stored lock of [pluginId].
  Future<void> clear(String pluginId) => _db.customUpdate(
    'UPDATE plugin_installs SET revoked_scope = NULL, '
    'revoked_subject = NULL, revoked_reason = NULL, revoked_version = NULL, '
    'revoked_at_us = NULL WHERE plugin_id = ?',
    variables: [Variable<String>(pluginId)],
    updates: const {},
  );
}

/// Combines the list in force with the stored locks. See the library
/// documentation.
final class RevocationPolicy {
  RevocationPolicy({
    required this.service,
    required this.locks,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final RevocationService service;
  final PluginLockStore locks;
  final DateTime Function() _clock;

  /// What revocation says about [row] now; writes or deletes the stored
  /// lock as needed.
  Future<RevocationBlock?> evaluate(InstalledPlugin row) async {
    final version = SemanticVersion.tryParse(row.version);
    final RevocationVerdict verdict = version == null
        ? const RevocationUnknown()
        : service.checkPackage(
            pluginId: row.pluginId,
            version: version,
            bundleSha256: row.bundleSha256,
            signerKeyId: row.signerKeyId,
          );
    final stored = await locks.read(row.pluginId);
    if (verdict is Revoked) {
      final lock = _lockOf(row, verdict.revocation);
      if (lock != stored) await locks.write(lock, at: _clock());
      return RevocationLocked(lock);
    }
    if (stored != null) {
      if (stored.appliesTo(row)) return RevocationLocked(stored);
      await locks.clear(row.pluginId); // what was revoked is no longer there
    }
    return verdict is RevocationUnknown ? const RevocationUnverified() : null;
  }

  PluginLock _lockOf(InstalledPlugin row, Revocation r) => switch (r) {
    KeyRevocation(:final keyId) => PluginLock(
      pluginId: row.pluginId,
      scope: RevocationScope.key,
      subject: keyId,
      reason: r.reason,
    ),
    PackageRevocation(:final bundleSha256) => PluginLock(
      pluginId: row.pluginId,
      scope: RevocationScope.package,
      subject: bundleSha256,
      reason: r.reason,
    ),
    PluginRevocation() => PluginLock(
      pluginId: row.pluginId,
      scope: RevocationScope.plugin,
      subject: row.pluginId,
      reason: r.reason,
      version: row.version,
    ),
  };
}
