/// Installed-plugin records: the `plugin_installs` table (library feature
/// `plugin`, version 5, update flag from 14) and the load-time file check (task 5.4 of
/// add-plugin-runtime; design D6, D9, D14; plugin-package spec, "Bundle
/// integrity hash").
///
/// **Source of truth.** The row, not the files. It holds the canonical
/// manifest exactly as verified at install (the bytes the signature covered,
/// with `bundle.sha256` inside), the SHA-256 of the staged `manifest.json`,
/// bundle and icon, the trust level and signer, and the install source. The
/// files under `plugins/<id>/<version>/` are only the bytes to execute and
/// are never trusted on their own: the manifest a plugin runs with is the
/// stored one, re-validated when the row is read; [InstalledPluginStore.checkFiles]
/// re-hashes the stored files against the row before a load, and the worker
/// re-hashes the bundle against `bundle.sha256` once more when it loads it
/// (`PluginBundle.sha256`). A file changed on disk after install is
/// therefore detected at load and reported as [InstalledFilesDamaged] (spec:
/// "Bundle tampered on device after install" -> `damaged`, offer reinstall).
///
/// **Any website.** The user may lift the list of websites of one plugin
/// (allow-any-host design D12). The choice is a row of the app's `settings`
/// table, [pluginAnyWebsiteSettingPrefix] and the plugin id, which no host
/// member reads or writes and no backup holds. Its value names the signer it
/// was made for, so it counts for no other one. [InstalledPlugin.allowlist] is
/// the one place that applies it.
///
/// Trust is not recomputed at load: the signature was checked at install,
/// and revocation is applied separately (tasks 5.3, 5.7).
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../gateway/gateway_plugins.dart';
import '../policy.dart';
import '../runtime/plugin_runtime.dart';
import 'archive_reader.dart' show manifestEntryName, signatureEntryName;
import 'consent_request.dart' show AnyWebsiteAfterUpdate;
import 'install_layout.dart';
import 'install_source.dart';
import 'package_integrity.dart';
import 'publisher_keys.dart';

/// The `plugin_installs` table: created by step `plugin_m0005_installs`
/// (feature version 5) of `pluginLibraryFeature`.
const String pluginInstallsTable = 'plugin_installs';

/// The SQL of the installs table (used by the library feature's step).
///
/// One row per installed plugin id. `version` is also the directory name
/// under `plugins/<id>/`. `manifest_json` is the canonical (RFC 8785)
/// manifest that was verified. Hashes are 64 lowercase hex digits.
/// `source_kind`/`source_value` are the update source of design D14; the
/// per-plugin update-check flag `update_checks` is added by
/// [addUpdateChecksColumnSql] (feature version 14).
const String createPluginInstallsTableSql =
    'CREATE TABLE plugin_installs ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'version TEXT NOT NULL, '
    "trust TEXT NOT NULL CHECK (trust IN ('first-party', 'unverified')), "
    'key_id TEXT, '
    'source_kind TEXT NOT NULL CHECK (source_kind IN '
    "('bundled', 'repo', 'url', 'file')), "
    'source_value TEXT NOT NULL, '
    'installed_at_us INTEGER NOT NULL, '
    'enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)), '
    'manifest_json TEXT NOT NULL, '
    'manifest_sha256 TEXT NOT NULL CHECK (length(manifest_sha256) = 64), '
    'bundle_file TEXT NOT NULL, '
    'bundle_sha256 TEXT NOT NULL CHECK (length(bundle_sha256) = 64), '
    'icon_file TEXT, '
    'icon_sha256 TEXT, '
    "CHECK (trust = 'unverified' OR key_id IS NOT NULL), "
    'CHECK ((icon_file IS NULL) = (icon_sha256 IS NULL))'
    ') WITHOUT ROWID';

/// SQL of feature version 14: the per-plugin update-check flag (task 5.17,
/// design D14). 1 = the host may contact the update source (the default,
/// also for every row that existed before); 0 = the user turned
/// "Check for updates" off. The flag only matters for sources that have an
/// update source ([InstallSourceKind.checksForUpdates]).
const String addUpdateChecksColumnSql =
    'ALTER TABLE plugin_installs ADD COLUMN update_checks INTEGER NOT NULL '
    'DEFAULT 1 CHECK (update_checks IN (0, 1))';

/// SQL of feature version 16 (task 5.24): whether the plugin was installed
/// from the unpacked form (a manifest link, or a repository release with
/// `manifest.json` and a bundle). 1 = the update source is read as a
/// manifest and the bundle beside it; 0 = a package (`.golpo`) source, the
/// default and the value of every row that existed before.
const String addSourceUnpackedColumnSql =
    'ALTER TABLE plugin_installs ADD COLUMN source_unpacked INTEGER NOT NULL '
    'DEFAULT 0 CHECK (source_unpacked IN (0, 1))';

/// What the detail screen states for a plugin without an update source
/// (spec, "Installed from a file").
const String updatesByHandNotice =
    'Updates for this plugin must be installed by hand.';

/// Where a plugin is checked for newer versions (design D14: `{ kind, value }`).
final class UpdateSource {
  const UpdateSource(this.kind, this.value, {this.unpacked = false});

  /// [InstallSourceKind.repo] (value: the repository address, as stored by
  /// the repository install) or [InstallSourceKind.url] (value: the package
  /// or manifest URL without userinfo, query string and fragment).
  final InstallSourceKind kind;

  /// The address, bounded by [maxInstallOriginChars].
  final String value;

  /// Whether [value] of kind [InstallSourceKind.url] is a manifest link
  /// (the unpacked form) and not a package link. A repository source needs
  /// no flag: each lookup applies the asset precedence afresh.
  final bool unpacked;

  @override
  String toString() => 'UpdateSource(${kind.name}, $value)';
}

/// One installed plugin, as recorded.
final class InstalledPlugin {
  InstalledPlugin({
    required this.pluginId,
    required this.version,
    required this.trust,
    required this.signerKeyId,
    required this.sourceKind,
    required this.sourceValue,
    required this.installedAt,
    required this.enabled,
    required this.manifest,
    required this.canonicalManifest,
    required this.manifestSha256,
    required this.bundleSha256,
    required this.iconSha256,
    this.updateChecks = true,
    this.sourceUnpacked = false,
    this.anyWebsiteAllowed = false,
  });

  final String pluginId;

  /// The installed version as written in the manifest; also the directory
  /// name under `plugins/<id>/`.
  final String version;

  final TrustLevel trust;

  /// The key that signed the installed package; null when unsigned.
  final String? signerKeyId;

  /// Where the package came from (the update source of design D14).
  final InstallSourceKind sourceKind;

  /// The source's address (file name, URL, repository), bounded.
  final String sourceValue;

  /// When the install committed (from the installer's clock), UTC.
  final DateTime installedAt;

  final bool enabled;

  /// The verified manifest (re-validated from [canonicalManifest]).
  final PluginManifest manifest;

  /// The canonical manifest text that was verified.
  final String canonicalManifest;

  /// SHA-256 of the installed `manifest.json` bytes.
  final String manifestSha256;

  /// SHA-256 of the installed bundle (equals `manifest.bundle.sha256`).
  final String bundleSha256;

  /// SHA-256 of the installed icon, null without one.
  final String? iconSha256;

  /// The user's per-plugin "Check for updates" choice (default on).
  final bool updateChecks;

  /// Whether the plugin was installed from the unpacked form (see
  /// [addSourceUnpackedColumnSql]).
  final bool sourceUnpacked;

  /// Whether the user allowed this plugin any website, for the author it has
  /// now (see [InstalledPluginStore.setAnyWebsite]).
  final bool anyWebsiteAllowed;

  /// Whether that choice means anything: the plugin names websites, and not
  /// any website itself.
  bool get canAllowAnyWebsite => _namesWebsites(manifest);

  /// What an update to [offered], signed by [offeredKeyId], does to the
  /// choice.
  AnyWebsiteAfterUpdate anyWebsiteAfter(
    PluginManifest offered, {
    required String? offeredKeyId,
  }) => !anyWebsiteAllowed || !_namesWebsites(offered)
      ? AnyWebsiteAfterUpdate.notChosen
      : anyWebsiteChoiceStays(
          installedKeyId: signerKeyId,
          offeredKeyId: offeredKeyId,
        )
      ? AnyWebsiteAfterUpdate.stays
      : AnyWebsiteAfterUpdate.ends;

  static bool _namesWebsites(PluginManifest manifest) {
    final declared = DomainAllowlist.fromManifest(manifest);
    return !declared.isEmpty && !declared.allowsAnyHost;
  }

  /// The websites this plugin may contact now: what its manifest declares,
  /// with the user's choice applied. Every check of a plugin's address takes
  /// this list, and nothing else builds one from a manifest.
  late final DomainAllowlist allowlist = switch (DomainAllowlist.fromManifest(
    manifest,
  )) {
    final declared when anyWebsiteAllowed => declared.withAnyHost(),
    final declared => declared,
  };

  /// The address updates are looked up at, or null for a plugin installed
  /// from a file or bundled with the app (they have no update source).
  UpdateSource? get updateSource => sourceKind.checksForUpdates
      ? UpdateSource(sourceKind, sourceValue, unpacked: sourceUnpacked)
      : null;

  /// Whether the host may contact [updateSource] now: it has one and the
  /// user has not turned checks off.
  bool get mayCheckForUpdates => updateSource != null && updateChecks;

  /// Whether the installed package was signed.
  bool get isSigned => signerKeyId != null;

  /// The gateway's view of this plugin (what `GatewayPluginDirectory`
  /// answers once it is backed by this table).
  /// [enabled] replaces the row's switch, [disabledReason] says why it is off.
  GatewayPlugin toGatewayPlugin({bool? enabled, String? disabledReason}) =>
      GatewayPlugin.fromManifest(
        manifest,
        allowlist: allowlist,
        enabled: enabled ?? this.enabled,
        disabledReason: disabledReason,
      );

  /// The scheduler's view, with the bundle at [layout]'s path. The worker
  /// re-hashes the bundle against [bundleSha256] on load.
  PluginBundle toBundle(InstallLayout layout) =>
      PluginBundle.fromManifest(manifest, bundlePath: bundleFile(layout).path);

  /// The installed directory under [layout].
  Directory directory(InstallLayout layout) =>
      layout.versionDir(pluginId, version);

  /// The installed bundle file under [layout].
  File bundleFile(InstallLayout layout) => File(
    '${directory(layout).path}${Platform.pathSeparator}${manifest.bundle.file}',
  );

  @override
  String toString() => 'InstalledPlugin($pluginId $version, ${trust.name})';
}

/// A stored row is not a valid installed-plugin record. Readers refuse it
/// (fail closed); the plugin is treated as damaged.
final class InstalledPluginCorruptionException implements Exception {
  const InstalledPluginCorruptionException(this.pluginId, this.reason);

  final String pluginId;

  /// Fixed text, never row content.
  final String reason;

  @override
  String toString() =>
      'InstalledPluginCorruptionException: the record of $pluginId is invalid '
      '($reason)';
}

/// Result of [InstalledPluginStore.checkFiles].
sealed class InstalledFilesCheck {
  const InstalledFilesCheck();
}

/// The files on disk are exactly the recorded ones.
final class InstalledFilesIntact extends InstalledFilesCheck {
  const InstalledFilesIntact(this.bundle);

  /// The bundle to load.
  final File bundle;
}

/// Why installed files cannot be loaded.
enum InstalledFilesProblem {
  /// The directory or a recorded file is missing.
  missing,

  /// The directory holds an entry that was not installed, or an entry is
  /// not a regular file (for example a link).
  unexpectedEntry,

  /// A file's bytes differ from the recorded SHA-256.
  hashMismatch,
}

/// The installed files changed after install: the plugin is `damaged` and
/// must not be loaded (spec, "Bundle tampered on device after install").
final class InstalledFilesDamaged extends InstalledFilesCheck {
  const InstalledFilesDamaged(this.problem, {this.entry});

  final InstalledFilesProblem problem;

  /// The entry name concerned, when there is one.
  final String? entry;

  @override
  String toString() => 'InstalledFilesDamaged(${problem.name}, $entry)';
}

/// Reads `plugin_installs`.
final class InstalledPluginStore {
  InstalledPluginStore(this._db);

  final LibraryDatabase _db;

  /// The record of [pluginId], or null. Throws
  /// [InstalledPluginCorruptionException] for an invalid row.
  Future<InstalledPlugin?> byId(String pluginId) async {
    final rows = await _db
        .customSelect(
          '$_selectRecords WHERE i.plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    return rows.isEmpty ? null : _recordOf(rows.single.data);
  }

  /// Whether a row exists for [pluginId] (valid or not).
  Future<bool> contains(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM plugin_installs WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Records the user's enabled/disabled choice for [pluginId] (task 5.8).
  /// Returns whether a row exists. Nothing else about the row changes.
  Future<bool> setEnabled(String pluginId, {required bool enabled}) async {
    final changed = await _db.customUpdate(
      'UPDATE plugin_installs SET enabled = ? WHERE plugin_id = ?',
      variables: [Variable<int>(enabled ? 1 : 0), Variable<String>(pluginId)],
      updates: const {},
    );
    return changed > 0;
  }

  /// Records the user's "Check for updates" choice for [pluginId].
  /// Returns whether a row exists.
  Future<bool> setUpdateChecks(String pluginId, {required bool enabled}) async {
    final changed = await _db.customUpdate(
      'UPDATE plugin_installs SET update_checks = ? WHERE plugin_id = ?',
      variables: [Variable<int>(enabled ? 1 : 0), Variable<String>(pluginId)],
      updates: const {},
    );
    return changed > 0;
  }

  /// Records the user's choice to let [pluginId] contact any website, for the
  /// author it has now, or takes it back. Returns false when it was not
  /// installed, or when [allowed] means nothing for it
  /// ([InstalledPlugin.canAllowAnyWebsite]). `PluginStateService.setAnyWebsite`
  /// is what the app calls: it also makes the choice take effect.
  Future<bool> setAnyWebsite(String pluginId, {required bool allowed}) =>
      _db.transaction(() async {
        if (!allowed) {
          await endAnyWebsiteChoice(_db, pluginId);
          return contains(pluginId);
        }
        final plugin = await byId(pluginId);
        if (plugin == null || !plugin.canAllowAnyWebsite) return false;
        await DriftSettingsStore(_db).setString(
          '$pluginAnyWebsiteSettingPrefix$pluginId',
          _anyWebsiteChoiceFor(plugin.signerKeyId, plugin.manifestSha256),
        );
        return true;
      });

  /// Every installed plugin, by id. Throws
  /// [InstalledPluginCorruptionException] for an invalid row.
  Future<List<InstalledPlugin>> all() async {
    final rows = await _db
        .customSelect('$_selectRecords ORDER BY i.plugin_id')
        .get();
    return [for (final r in rows) _recordOf(r.data)];
  }

  /// `(plugin id, version)` of every row without validating the rest (for
  /// recovery, which must work around a corrupt row).
  Future<List<(String, String)>> idsAndVersions() async {
    final rows = await _db
        .customSelect('SELECT plugin_id, version FROM plugin_installs')
        .get();
    return [
      for (final r in rows)
        (r.read<String>('plugin_id'), r.read<String>('version')),
    ];
  }

  /// Checks the installed files of [plugin] under [layout] against the row:
  /// the version directory is a real directory holding exactly
  /// `manifest.json`, the bundle, the icon when recorded and `signature`
  /// when signed, each a regular file, and the manifest, bundle and icon
  /// hash to the recorded values. Run before every load.
  Future<InstalledFilesCheck> checkFiles(
    InstalledPlugin plugin,
    InstallLayout layout,
  ) async {
    final dir = plugin.directory(layout);
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      return const InstalledFilesDamaged(InstalledFilesProblem.missing);
    }
    final icon = plugin.manifest.icon;
    final expected = <String, String?>{
      manifestEntryName: plugin.manifestSha256,
      plugin.manifest.bundle.file: plugin.bundleSha256,
      if (icon != null) icon.file: plugin.iconSha256,
      if (plugin.isSigned) signatureEntryName: null,
    };
    final seen = <String>{};
    await for (final entry in dir.list(followLinks: false)) {
      final name = baseNameOf(entry.path);
      if (!expected.containsKey(name) || entry is! File) {
        return InstalledFilesDamaged(
          InstalledFilesProblem.unexpectedEntry,
          entry: name,
        );
      }
      seen.add(name);
    }
    for (final MapEntry(key: name, value: sha) in expected.entries) {
      if (!seen.contains(name)) {
        return InstalledFilesDamaged(
          InstalledFilesProblem.missing,
          entry: name,
        );
      }
      if (sha == null) continue;
      final String actual;
      try {
        actual = await sha256OfFile(
          '${dir.path}${Platform.pathSeparator}$name',
          maxBytes: maxPackageBytes,
        );
      } on Exception {
        return InstalledFilesDamaged(
          InstalledFilesProblem.hashMismatch,
          entry: name,
        );
      }
      if (!constantTimeEquals(actual, sha)) {
        return InstalledFilesDamaged(
          InstalledFilesProblem.hashMismatch,
          entry: name,
        );
      }
    }
    return InstalledFilesIntact(plugin.bundleFile(layout));
  }
}

/// Every record with the user's choice of any website beside it.
const String _selectRecords =
    'SELECT i.*, s.value AS any_website FROM plugin_installs i '
    "LEFT JOIN settings s ON s.key = '$pluginAnyWebsiteSettingPrefix' "
    '|| i.plugin_id';

/// What the choice of any website is stored as: whom it was made for. A
/// signed plugin's author is its key. Nothing says who made the next version
/// of an unsigned one, so there the choice is for this version only.
String _anyWebsiteChoiceFor(String? signerKeyId, String manifestSha256) =>
    signerKeyId == null ? 'unsigned:$manifestSha256' : 'key:$signerKeyId';

/// Whether the choice stays over an update from [installedKeyId] to
/// [offeredKeyId]. Only one key on both sides says it is the same author.
bool anyWebsiteChoiceStays({
  required String? installedKeyId,
  required String? offeredKeyId,
}) => offeredKeyId != null && offeredKeyId == installedKeyId;

/// Forgets the user's choice of any website for [pluginId]. Run in the
/// transaction that installs it, removes it or changes its signing key.
Future<void> endAnyWebsiteChoice(LibraryDatabase db, String pluginId) =>
    DriftSettingsStore(db).remove('$pluginAnyWebsiteSettingPrefix$pluginId');

/// The row values for a new install (used by the installer).
List<Variable<Object>> installRowValues({
  required String pluginId,
  required String version,
  required TrustLevel trust,
  required String? keyId,
  required InstallSourceKind sourceKind,
  required String sourceValue,
  required DateTime installedAt,
  required bool enabled,
  required String canonicalManifest,
  required String manifestSha256,
  required String bundleFile,
  required String bundleSha256,
  required String? iconFile,
  required String? iconSha256,
  bool sourceUnpacked = false,
}) => [
  Variable<String>(pluginId),
  Variable<String>(version),
  Variable<String>(trustWireName(trust)),
  Variable<String>(keyId),
  Variable<String>(sourceKind.wireName),
  Variable<String>(sourceValue),
  Variable<int>(installedAt.microsecondsSinceEpoch),
  Variable<int>(enabled ? 1 : 0),
  Variable<String>(canonicalManifest),
  Variable<String>(manifestSha256),
  Variable<String>(bundleFile),
  Variable<String>(bundleSha256),
  Variable<String>(iconFile),
  Variable<String>(iconSha256),
  Variable<int>(sourceUnpacked ? 1 : 0),
];

/// The INSERT matching [installRowValues].
const String insertInstallRowSql =
    'INSERT INTO plugin_installs (plugin_id, version, trust, key_id, '
    'source_kind, source_value, installed_at_us, enabled, manifest_json, '
    'manifest_sha256, bundle_file, bundle_sha256, icon_file, icon_sha256, '
    'source_unpacked) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)';

/// The stored name of [level].
String trustWireName(TrustLevel level) => switch (level) {
  TrustLevel.firstParty => 'first-party',
  TrustLevel.unverified => 'unverified',
};

InstalledPlugin _recordOf(Map<String, Object?> row) {
  final id = row['plugin_id'];
  if (id is! String) {
    throw const InstalledPluginCorruptionException('?', 'no plugin id');
  }
  Never corrupt(String reason) =>
      throw InstalledPluginCorruptionException(id, reason);

  final version = row['version'];
  final keyId = row['key_id'];
  final sourceValue = row['source_value'];
  final installedAt = row['installed_at_us'];
  final enabled = row['enabled'];
  final updateChecks = row['update_checks'];
  final sourceUnpacked = row['source_unpacked'] ?? 0;
  final manifestText = row['manifest_json'];
  final manifestSha = row['manifest_sha256'];
  final bundleFile = row['bundle_file'];
  final bundleSha = row['bundle_sha256'];
  final iconFile = row['icon_file'];
  final iconSha = row['icon_sha256'];
  if (version is! String ||
      installPathSegmentProblem(id) != null ||
      installPathSegmentProblem(version) != null) {
    corrupt('id or version');
  }
  final trust = switch (row['trust']) {
    'first-party' => TrustLevel.firstParty,
    'unverified' => TrustLevel.unverified,
    _ => corrupt('trust'),
  };
  final kindText = row['source_kind'];
  final kind = kindText is String
      ? InstallSourceKind.fromWireName(kindText)
      : null;
  if (kind == null) corrupt('source kind');
  if (keyId != null &&
      (keyId is! String || PublisherKey.fromKeyId(keyId) == null)) {
    corrupt('key id');
  }
  if (trust == TrustLevel.firstParty && keyId == null) corrupt('trust');
  if (sourceValue is! String || installedAt is! int || enabled is! int) {
    corrupt('fields');
  }
  if (enabled != 0 && enabled != 1) corrupt('enabled');
  if (updateChecks != 0 && updateChecks != 1) corrupt('update checks');
  if (sourceUnpacked != 0 && sourceUnpacked != 1) corrupt('source form');
  if (manifestText is! String ||
      manifestSha is! String ||
      !isSha256Hex(manifestSha) ||
      bundleFile is! String ||
      bundleSha is! String ||
      !isSha256Hex(bundleSha)) {
    corrupt('manifest or hashes');
  }
  if ((iconFile == null) != (iconSha == null) ||
      (iconSha != null && (iconSha is! String || !isSha256Hex(iconSha)))) {
    corrupt('icon');
  }

  final PluginManifest manifest;
  try {
    final json = decodeStrictJson(utf8.encode(manifestText));
    if (json is! Map<String, Object?>) corrupt('manifest');
    manifest = validateManifest(json).manifest ?? corrupt('manifest');
  } on StrictJsonException {
    corrupt('manifest');
  }
  if (manifest.id != id ||
      manifest.version.toString() != version ||
      manifest.keyId != keyId ||
      manifest.bundle.file != bundleFile ||
      manifest.bundle.sha256 != bundleSha ||
      manifest.icon?.file != iconFile ||
      manifest.icon?.sha256 != iconSha) {
    corrupt('manifest does not match the row');
  }
  return InstalledPlugin(
    pluginId: id,
    version: version,
    trust: trust,
    signerKeyId: keyId as String?,
    sourceKind: kind,
    sourceValue: sourceValue,
    installedAt: DateTime.fromMicrosecondsSinceEpoch(installedAt, isUtc: true),
    enabled: enabled == 1,
    updateChecks: updateChecks == 1,
    sourceUnpacked: sourceUnpacked == 1,
    anyWebsiteAllowed:
        row['any_website'] == _anyWebsiteChoiceFor(keyId, manifestSha),
    manifest: manifest,
    canonicalManifest: manifestText,
    manifestSha256: manifestSha,
    bundleSha256: bundleSha,
    iconSha256: iconSha as String?,
  );
}
