/// Bundled first-party plugins: the catalog port, the install source, the
/// seeding marker and the seeder (task 5.5 of add-plugin-runtime; design
/// "Bundled plugins"; plugin-management spec, "Bundled first-party
/// plugins", "Restore built-in plugins").
///
/// **Where the packages come from.** This package is pure Dart and never
/// reads Flutter assets. The app supplies a [BundledPluginCatalog] (the app
/// adapter reads `assets/plugins/index.json`, parsed by
/// [BundledPluginIndex], and the `.golpo` files it lists). Adding the real
/// reference plugins is a data change: more entries in the index.
///
/// **Nothing the catalog says is trusted.** A [BundledPluginPackage]'s id
/// and version are only the names the seeder uses to decide whether to
/// install. The package goes through the installer like any other (archive
/// limits, hashes, signature, API version, pin, revocation), and the
/// consent hook the seeder passes accepts only a package whose verified
/// manifest has the listed id and version AND is classified first-party. A
/// bundled package that is not first-party signed is refused, never
/// auto-consented.
///
/// **Seed or offer** (open-store-plugins design D3). What follows describes
/// [BundledPluginMode.seed], the default. In [BundledPluginMode.offer] a
/// launch installs nothing: it only brings installed bundled plugins to a
/// newer bundled version, and every other one is
/// [BundledSeedStatus.offered], whether it was removed or never installed.
/// [BundledPluginSeeder.restoreBuiltIns] installs nothing either. In both
/// modes [BundledPluginSeeder.installOffered] installs one bundled plugin
/// after asking the caller's consent hook, which only ever sees a package
/// that is first-party and has the listed id and version. A plugin that is
/// [BundledPluginPackage.onlyOnRequest] is offered in both modes.
///
/// **First launch.** [BundledPluginSeeder.seedOnFirstLaunch] installs every
/// bundled plugin that was never seeded. "Seeded" is remembered per plugin
/// id in `plugin_bundled_seeded` (library feature `plugin`, version 7), so
/// a plugin the user removed stays removed on later launches, and a newly
/// added bundled plugin (an app update) is installed once. The call is
/// idempotent and safe on every launch. The marker is written after the
/// install commits; a crash between the two is repaired on the next call
/// (a row without a marker gets its marker), and a crash before the commit
/// leaves nothing (installer recovery) and the plugin is seeded again.
/// One bad package never stops the others; each result is reported.
///
/// **Restore.** [BundledPluginSeeder.restoreBuiltIns] installs every bundled
/// plugin that is not installed now, whatever its marker. It never touches
/// an installed plugin (no reset, never a downgrade of a newer sideloaded
/// version). Removal wipes a plugin's data (task 5.9), so a restored plugin
/// starts with fresh, empty data.
///
/// **Newer bundled version.** When a plugin is installed at an older
/// version than the bundled one, the seeder runs the package through the
/// installer, which hands it to the installer's `onUpdate` handler (the
/// shared update path, task 5.6). Without a handler the result is
/// [BundledSeedStatus.updateAvailable] and nothing changes. The shared update
/// path (`PluginUpdater`) treats the package as a bundled update of the id
/// the catalog lists (task 5.30): the pin, the downgrade rule and the
/// permission diff apply, a package of another installed id is refused, and
/// a first-party version with nothing to approve is applied without asking
/// (spec, "Newer bundled version after an app update"), keeping the
/// plugin's data. Whatever needs approval is never auto-consented: the
/// seeder's `updateConsent` hook (default: decline) is what the update path
/// asks. The same or an older bundled version is a no-op.
library;

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'consent_request.dart';
import 'install_outcome.dart';
import 'install_source.dart';
import 'installer.dart';
import 'never_released.dart';
import 'open_edition_only.dart';
import 'publisher_keys.dart';

/// The `plugin_bundled_seeded` table (library feature `plugin`, version 7):
/// one row per bundled plugin id that was seeded once.
const String bundledSeededTable = 'plugin_bundled_seeded';

/// The SQL of the seeding marker table.
const String createBundledSeededTableSql =
    'CREATE TABLE plugin_bundled_seeded ('
    'plugin_id TEXT NOT NULL PRIMARY KEY, '
    'seeded_at_us INTEGER NOT NULL'
    ') WITHOUT ROWID';

/// Path of the bundled-plugin index inside `app/` (written, with the
/// packages it lists, by `tools/bundle-plugins.sh`).
const bundledIndexAssetPath = 'assets/plugins/index.json';

/// The Flutter asset key of the index (an asset of the app itself).
const bundledIndexAssetKey = bundledIndexAssetPath;

/// The `format` member of the index.
const bundledIndexFormat = 'golpo-bundled-plugins';

/// The only supported `version` of the index.
const bundledIndexVersion = 1;

/// One bundled package: its listed id and version and a way to read it.
final class BundledPluginPackage {
  const BundledPluginPackage({
    required this.id,
    required this.version,
    required this.open,
    String? name,
    this.description = '',
  }) : name = name ?? id;

  /// The plugin id the index lists (checked against the verified manifest).
  final String id;

  /// The version the index lists (checked against the verified manifest).
  final String version;

  /// The name the index lists, to show a plugin that is not installed; the id
  /// when the catalog has none. Display text only: the consent screen and an
  /// installed plugin show the verified manifest.
  final String name;

  /// What the index says the plugin does. Display text only, like [name].
  final String description;

  /// The package archive's bytes.
  final Stream<List<int>> Function() open;

  /// Whether only the user installs this plugin, also where the app installs
  /// its other plugins by itself ([openEditionOnlyPluginIds]).
  bool get onlyOnRequest => openEditionOnlyPluginIds.contains(id);
}

/// The bundled packages of this app build (the app implements it over its
/// asset bundle).
abstract interface class BundledPluginCatalog {
  /// Every bundled package. May throw when the catalog cannot be read; the
  /// seeder reports that instead of failing.
  Future<List<BundledPluginPackage>> packages();

  /// The id of every plugin in the index, including entries [packages] leaves
  /// out (a placeholder in a product build), [neverReleasedPluginIds] and
  /// [openEditionOnlyPluginIds]:
  /// only the first-party key may publish under them (open-store-plugins
  /// design D6). May throw; the
  /// installer then refuses packages that are not first-party.
  Future<Set<String>> reservedIds();
}

/// One entry of the index file.
final class BundledIndexEntry {
  const BundledIndexEntry({
    required this.id,
    required this.version,
    required this.name,
    required this.description,
    required this.file,
    required this.placeholder,
  });

  final String id;
  final String version;

  /// The manifest's name and description, copied by the bundling script.
  final String name;
  final String description;

  /// Path of the package relative to the folder of the index.
  final String file;

  /// Signed with the TEST ONLY placeholder first-party key (see
  /// docs/first-party-key.md): never listed in a product build.
  final bool placeholder;
}

/// The parsed `assets/plugins/index.json`:
///
/// ```json
/// {"format":"golpo-bundled-plugins","version":1,
///  "plugins":[{"id":"x.y","version":"1.2.0","name":"X","description":"Y.",
///              "file":"x.golpo","placeholder":true}]}
/// ```
final class BundledPluginIndex {
  BundledPluginIndex._(List<BundledIndexEntry> entries)
    : entries = List.unmodifiable(entries);

  /// Parses [bytes]; throws [FormatException] for anything unexpected.
  factory BundledPluginIndex.parse(List<int> bytes) {
    if (bytes.length > maxBundledIndexBytes) {
      throw const FormatException('bundled plugin index is too large');
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('bundled plugin index is not valid JSON');
    }
    if (json is! Map<String, Object?> ||
        json['format'] != bundledIndexFormat ||
        json['version'] != bundledIndexVersion ||
        json['plugins'] is! List<Object?>) {
      throw const FormatException('bundled plugin index has the wrong shape');
    }
    final list = json['plugins']! as List<Object?>;
    if (list.length > maxBundledPlugins) {
      throw const FormatException('bundled plugin index lists too many');
    }
    final entries = <BundledIndexEntry>[];
    final ids = <String>{};
    for (final item in list) {
      if (item is! Map<String, Object?>) {
        throw const FormatException('bundled plugin entry is not an object');
      }
      final id = item['id'];
      final version = item['version'];
      final name = item['name'];
      final description = item['description'];
      final file = item['file'];
      final placeholder = item['placeholder'] ?? false;
      if (id is! String ||
          id.isEmpty ||
          version is! String ||
          SemanticVersion.tryParse(version) == null ||
          name is! String ||
          !_isDisplayText(name, maxBundledNameChars) ||
          description is! String ||
          !_isDisplayText(description, maxBundledDescriptionChars) ||
          file is! String ||
          file.isEmpty ||
          file.startsWith('/') ||
          file.contains('..') ||
          placeholder is! bool) {
        throw const FormatException('bundled plugin entry is invalid');
      }
      if (!ids.add(id)) {
        throw FormatException('bundled plugin $id is listed twice');
      }
      entries.add(
        BundledIndexEntry(
          id: id,
          version: version,
          name: name,
          description: description,
          file: file,
          placeholder: placeholder,
        ),
      );
    }
    return BundledPluginIndex._(entries);
  }

  final List<BundledIndexEntry> entries;

  /// The entries this app build lists. A product build leaves out every
  /// placeholder and, by the fixed rule, every [neverReleasedPluginIds],
  /// also when its package is in the bundle and signed. The same goes for
  /// every [openEditionOnlyPluginIds] in any build that is not of the
  /// [openEdition].
  List<BundledIndexEntry> offeredEntries({
    required bool productBuild,
    required bool openEdition,
  }) => [
    for (final e in entries)
      if ((!productBuild ||
              !e.placeholder && !neverReleasedPluginIds.contains(e.id)) &&
          (openEdition || !openEditionOnlyPluginIds.contains(e.id)))
        e,
  ];

  /// The ids reserved for Golpo's own key: every entry, placeholders
  /// included, and the plugins that a finished version or the store edition
  /// does not even list.
  Set<String> get ids => {
    for (final e in entries) e.id,
    ...neverReleasedPluginIds,
    ...openEditionOnlyPluginIds,
  };

  /// Not blank and at most [max] characters, counted as the manifest rules
  /// count them.
  static bool _isDisplayText(String text, int max) =>
      text.trim().isNotEmpty && text.runes.length <= max;
}

/// A bundled package as an install source (kind `bundled`).
final class BundledPluginSource implements InstallSource {
  BundledPluginSource(this.package) : origin = boundedOrigin(package.id);

  final BundledPluginPackage package;

  @override
  InstallSourceKind get kind => InstallSourceKind.bundled;

  /// The listed plugin id.
  @override
  final String origin;

  @override
  Stream<List<int>> open() => package.open();
}

/// Reads and writes `plugin_bundled_seeded`.
final class BundledSeedStore {
  BundledSeedStore(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final LibraryDatabase _db;
  final DateTime Function() _clock;

  /// Whether [pluginId] was seeded once.
  Future<bool> isSeeded(String pluginId) async {
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM plugin_bundled_seeded WHERE plugin_id = ?',
          variables: [Variable<String>(pluginId)],
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Records that [pluginId] was seeded (idempotent).
  Future<void> markSeeded(String pluginId) => _db.customInsert(
    'INSERT OR IGNORE INTO plugin_bundled_seeded (plugin_id, seeded_at_us) '
    'VALUES (?, ?)',
    variables: [
      Variable<String>(pluginId),
      Variable<int>(_clock().toUtc().microsecondsSinceEpoch),
    ],
    updates: const {},
  );

  /// Every seeded plugin id.
  Future<Set<String>> all() async {
    final rows = await _db
        .customSelect('SELECT plugin_id FROM plugin_bundled_seeded')
        .get();
    return {for (final r in rows) r.read<String>('plugin_id')};
  }
}

/// What an app start does with the bundled plugins (open-store-plugins
/// design D3). The app chooses; the host knows no edition.
enum BundledPluginMode {
  /// Installs every bundled plugin that was never installed.
  seed,

  /// Installs none; the user installs them one by one
  /// ([BundledPluginSeeder.installOffered]).
  offer,
}

/// What happened to one bundled plugin.
enum BundledSeedStatus {
  /// Installed now.
  installed,

  /// Already installed at the bundled version or newer: nothing done.
  current,

  /// Seeded before and not installed now (the user removed it): left alone
  /// by [BundledPluginSeeder.seedOnFirstLaunch].
  removedByUser,

  /// Not installed, and left so because the mode is
  /// [BundledPluginMode.offer] or the plugin is
  /// [BundledPluginPackage.onlyOnRequest].
  offered,

  /// The user did not accept the consent screen of
  /// [BundledPluginSeeder.installOffered]; nothing was installed.
  cancelled,

  /// [BundledPluginSeeder.installOffered] was asked for an id the catalog
  /// does not list.
  notBundled,

  /// Installed at an older version, a newer one is bundled and the
  /// installer has no update handler: nothing changed.
  updateAvailable,

  /// The update handler took the newer bundled version; see
  /// [BundledSeedResult.outcome].
  updateHandled,

  /// The package is not signed by a first-party key (or not at all): never
  /// installed from the bundle.
  notFirstParty,

  /// The verified package's id or version differs from the catalog entry.
  mismatch,

  /// The installer refused or failed; see [BundledSeedResult.outcome].
  failed,

  /// The catalog entry itself is unusable (bad version).
  invalidEntry,

  /// The catalog could not be read ([BundledSeedReport.catalogError]).
  catalogUnavailable,
}

/// The result for one bundled plugin.
final class BundledSeedResult {
  const BundledSeedResult(
    this.pluginId,
    this.version,
    this.status, {
    this.outcome,
  });

  final String pluginId;
  final String version;
  final BundledSeedStatus status;

  /// The installer's outcome when it ran.
  final InstallOutcome? outcome;

  /// Whether this result needs attention (a refusal or failure).
  bool get isProblem => switch (status) {
    BundledSeedStatus.notFirstParty ||
    BundledSeedStatus.mismatch ||
    BundledSeedStatus.notBundled ||
    BundledSeedStatus.failed ||
    BundledSeedStatus.invalidEntry ||
    BundledSeedStatus.catalogUnavailable => true,
    _ => false,
  };

  @override
  String toString() =>
      'BundledSeedResult($pluginId $version ${status.name}'
      '${outcome == null ? '' : ', $outcome'})';
}

/// All results of one seeding or restore run.
final class BundledSeedReport {
  BundledSeedReport(List<BundledSeedResult> results, {this.catalogError})
    : results = List.unmodifiable(results);

  final List<BundledSeedResult> results;

  /// Why the catalog could not be read, if it could not.
  final Object? catalogError;

  /// The results with [BundledSeedResult.isProblem].
  List<BundledSeedResult> get problems => [
    for (final r in results)
      if (r.isProblem) r,
  ];

  /// The result for [pluginId], or null.
  BundledSeedResult? of(String pluginId) {
    for (final r in results) {
      if (r.pluginId == pluginId) return r;
    }
    return null;
  }

  @override
  String toString() => 'BundledSeedReport($results)';
}

/// Seeds and restores the bundled first-party plugins.
final class BundledPluginSeeder {
  BundledPluginSeeder({
    required this.installer,
    required this.catalog,
    required this.store,
    this.mode = BundledPluginMode.seed,
    this.updateConsent = _declineUpdates,
  });

  final PluginInstaller installer;
  final BundledPluginCatalog catalog;
  final BundledSeedStore store;

  /// Whether a launch installs the bundled plugins or only offers them.
  final BundledPluginMode mode;

  /// The consent hook the update path may use for a newer bundled version
  /// (a permission change needs the user's approval; the default declines, and
  /// the user then updates from the plugin's screen, see [updateBundled]).
  /// Fresh installs never use it: seeding and restoring accept a first-party
  /// package without a sheet, [installOffered] asks its caller's hook.
  final ConsentHook updateConsent;

  Future<void> _queue = Future.value();

  /// Installs every bundled plugin that was never seeded, and offers newer
  /// bundled versions of installed ones to the update path. In
  /// [BundledPluginMode.offer] only the second part. Idempotent.
  Future<BundledSeedReport> seedOnFirstLaunch() =>
      _serialized(() => _run(restore: false));

  /// Installs every bundled plugin that is not installed now ("Restore
  /// built-in plugins"). Never resets or downgrades an installed plugin.
  /// Installs nothing in [BundledPluginMode.offer], and never a plugin that is
  /// [BundledPluginPackage.onlyOnRequest]: those need the user's consent.
  Future<BundledSeedReport> restoreBuiltIns() =>
      _serialized(() => _run(restore: true));

  /// Offers the newer bundled version of the installed plugin [pluginId] to
  /// the update path with [consent]: the user tapped Update after the launch
  /// run left a version alone because it asks for new access. Data, settings,
  /// secrets and sign-in stay, as in any update. Never installs a plugin that
  /// is not installed, and never downgrades. Null when nothing newer is
  /// bundled for [pluginId].
  Future<BundledSeedResult?> updateBundled(
    String pluginId, {
    required ConsentHook consent,
  }) => _serialized(() async {
    for (final package in await catalog.packages()) {
      if (package.id != pluginId) continue;
      final installed = await installer.installed.byId(pluginId);
      if (installed == null ||
          !isNewerBundled(package.version, installed.version)) {
        return null;
      }
      return _update(package, consent);
    }
    return null;
  });

  /// Whether [bundled] is a newer version than [installed]. An unreadable
  /// version never is.
  static bool isNewerBundled(String bundled, String installed) {
    final a = SemanticVersion.tryParse(bundled);
    final b = SemanticVersion.tryParse(installed);
    return a != null && b != null && a.compareTo(b) > 0;
  }

  Future<BundledSeedResult> _update(
    BundledPluginPackage package,
    ConsentHook consent,
  ) async {
    final outcome = await installer.install(
      BundledPluginSource(package),
      consent: consent,
    );
    return outcome is AlreadyInstalled
        ? BundledSeedResult(
            package.id,
            package.version,
            BundledSeedStatus.updateAvailable,
          )
        : BundledSeedResult(
            package.id,
            package.version,
            BundledSeedStatus.updateHandled,
            outcome: outcome,
          );
  }

  /// Installs the bundled plugin [pluginId] in either mode, after [consent].
  ///
  /// The package is read from the catalog, so no network is used, and goes
  /// through the installer. [consent] is asked only for a package that is
  /// signed by the first-party key and has the listed id and version;
  /// anything else is refused before it ([BundledSeedStatus.notFirstParty],
  /// [BundledSeedStatus.mismatch]). An installed plugin is left alone
  /// ([BundledSeedStatus.current]), also when a newer version is bundled:
  /// that is an update.
  ///
  /// Not serialised with the other calls: it waits for the user, and the
  /// installer decides between two installs of one id.
  Future<BundledSeedResult> installOffered(
    String pluginId, {
    required ConsentHook consent,
    InstallCancellation? cancellation,
  }) async {
    final List<BundledPluginPackage> packages;
    try {
      packages = await catalog.packages();
    } on Object catch (_) {
      return BundledSeedResult(
        pluginId,
        '',
        BundledSeedStatus.catalogUnavailable,
      );
    }
    final package = packages.where((p) => p.id == pluginId).firstOrNull;
    if (package == null) {
      return BundledSeedResult(pluginId, '', BundledSeedStatus.notBundled);
    }
    if (SemanticVersion.tryParse(package.version) == null) {
      return BundledSeedResult(
        pluginId,
        package.version,
        BundledSeedStatus.invalidEntry,
      );
    }
    if (await installer.installed.contains(pluginId)) {
      await store.markSeeded(pluginId);
      return BundledSeedResult(
        pluginId,
        package.version,
        BundledSeedStatus.current,
      );
    }
    return _installFresh(package, consent: consent, cancellation: cancellation);
  }

  Future<T> _serialized<T>(Future<T> Function() body) {
    final run = _queue.then((_) => body());
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<BundledSeedReport> _run({required bool restore}) async {
    final List<BundledPluginPackage> packages;
    try {
      packages = await catalog.packages();
    } on Object catch (e) {
      return BundledSeedReport(const [
        BundledSeedResult('', '', BundledSeedStatus.catalogUnavailable),
      ], catalogError: e);
    }
    final results = <BundledSeedResult>[];
    for (final package in packages) {
      try {
        results.add(await _one(package, restore: restore));
      } on Object catch (_) {
        // A damaged record or storage error for one plugin must not stop
        // the others.
        results.add(
          BundledSeedResult(
            package.id,
            package.version,
            BundledSeedStatus.failed,
          ),
        );
      }
    }
    return BundledSeedReport(results);
  }

  Future<BundledSeedResult> _one(
    BundledPluginPackage package, {
    required bool restore,
  }) async {
    BundledSeedResult result(BundledSeedStatus s, [InstallOutcome? o]) =>
        BundledSeedResult(package.id, package.version, s, outcome: o);

    final bundled = SemanticVersion.tryParse(package.version);
    if (bundled == null) return result(BundledSeedStatus.invalidEntry);

    final rows = {
      for (final (id, v) in await installer.installed.idsAndVersions()) id: v,
    };
    final installedVersion = rows[package.id];
    if (installedVersion != null) {
      // Installed (by us, earlier, or by hand): remember it was seeded so a
      // later removal sticks, and repair a crash between commit and marker.
      await store.markSeeded(package.id);
      if (restore || !isNewerBundled(package.version, installedVersion)) {
        return result(BundledSeedStatus.current);
      }
      return _update(package, updateConsent);
    }

    if (mode == BundledPluginMode.offer || package.onlyOnRequest) {
      return result(BundledSeedStatus.offered);
    }
    if (!restore && await store.isSeeded(package.id)) {
      return result(BundledSeedStatus.removedByUser);
    }
    return _installFresh(package);
  }

  /// Installs [package], whose id is not installed. A package that is not
  /// first-party, or not the one the catalog lists, is declined before
  /// [consent] is asked; without [consent] a good one is accepted.
  Future<BundledSeedResult> _installFresh(
    BundledPluginPackage package, {
    ConsentHook? consent,
    InstallCancellation? cancellation,
  }) async {
    BundledSeedResult result(BundledSeedStatus s, InstallOutcome o) =>
        BundledSeedResult(package.id, package.version, s, outcome: o);

    BundledSeedStatus? declined;
    final outcome = await installer.install(
      BundledPluginSource(package),
      cancellation: cancellation,
      consent: (request) async {
        if (request.trust != TrustLevel.firstParty) {
          declined = BundledSeedStatus.notFirstParty;
          return ConsentDecision.decline;
        }
        if (request.pluginId != package.id ||
            request.version != package.version) {
          declined = BundledSeedStatus.mismatch;
          return ConsentDecision.decline;
        }
        return consent == null ? ConsentDecision.accept : consent(request);
      },
    );
    switch (outcome) {
      case Installed():
        await store.markSeeded(package.id);
        return result(BundledSeedStatus.installed, outcome);
      case InstallConflict() ||
          UpdateRefused(reason: UpdateRefusal.sameVersion):
        // Another install of the id won the race.
        await store.markSeeded(package.id);
        return result(BundledSeedStatus.current, outcome);
      case ReservedPluginId():
        return result(BundledSeedStatus.notFirstParty, outcome);
      case InstallCancelled() when declined != null:
        return result(declined!, outcome);
      case InstallCancelled() when consent != null:
        return result(BundledSeedStatus.cancelled, outcome);
      default:
        return result(BundledSeedStatus.failed, outcome);
    }
  }
}

Future<ConsentDecision> _declineUpdates(ConsentRequest _) async =>
    ConsentDecision.decline;
