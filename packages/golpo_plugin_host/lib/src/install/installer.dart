/// The plugin installer (task 5.4 of add-plugin-runtime; design D6, D9,
/// D10, D14, D15; plugin-management spec, "Install from URL, QR code or
/// file", "Pre-install consent summary", "Installing a plugin id that is
/// already installed", "Unsupported API version handling", "App Store-safe
/// mode"; threats T10, T11, T16).
///
/// [PluginInstaller.install] runs one package through explicit stages
/// ([InstallStage]) and returns a typed [InstallOutcome]; an expected
/// refusal is never an exception:
///
/// 0. **Source gate.** In App Store-safe mode only bundled sources are
///    accepted; any other source is refused before it is read
///    ([SourceNotAllowed]), so nothing is staged.
/// 1. **Stage.** A fresh `staging/install-<random>/` (mode 0700) is created
///    under the root lock and owned by this install. The source stream is
///    read by the archive reader, which refuses it as soon as more than
///    `maxArchiveBytes` arrive (declared sizes are never trusted), and
///    extracts into its own `golpo-staging-<random>/` inside. Nothing from
///    the package is written anywhere else before commit. A link source
///    (`UrlPackageSource`) that fails to download is
///    [PackageDownloadRefused], or `package.too-large` past the budget.
///    A [StagingInstallSource] (a manifest link, task 5.23) stages its own
///    files into the same directory instead, with the same refusals; from
///    here on its package takes the archive's path unchanged (design D15).
/// 2. **Validate.** Archive layout, manifest, hashes and signature
///    (`ArchiveReader`, `PackageVerifier`, unchanged), then API
///    compatibility against the host ([ApiIncompatibleRefused]), then the id
///    and version as directory names ([UnsafeInstallPath]), then policy: the
///    trust level re-derived from the shipped first-party keys must be
///    allowed ([TrustNotAllowed]), and neither the bundle nor the plugin id
///    and version may be revoked ([PackageRevoked]).
/// 3. **Trust.** The trust store compares the signer with the id's pin;
///    refusals become [PublisherRefused]. While a removal of the id is
///    pending (its tombstone exists) the package is [RemovalPending], fresh
///    install or update alike. If the id is already installed the package
///    belongs to the update path (task 5.6): the injected [UpdateHandler]
///    gets it with the staging still in place, or, without one,
///    [AlreadyInstalled] is returned. A fresh install never inherits an
///    installed plugin's data.
///
///    **The one choke point (task 5.30).** This is the only place an
///    installed id is detected, and every source reaches it: a file, a
///    package link (`UrlPackageSource`), a repository release (`.golpo` or
///    manifest and bundle), a manifest link, a manifest file and a bundled
///    package all run through [install]; update checks
///    (`PluginUpdater.update`, `LinkUpdateChecker.applyUpdate`) and bundled
///    updates (`BundledPluginSeeder`) call [install] too. So a package of an
///    installed id always meets the pin (key, rotation statement, unsigned
///    never over signed) before this point and the update rules (downgrade,
///    permission diff, consent) after it, and never the fresh-install
///    commit below, which refuses an id that has a row.
///
///    **Reserved ids** (open-store-plugins design D6). Before the package is
///    handed to the update path or shown at consent, an id in
///    [PluginInstaller.reservedIds] (every plugin of the app's bundled index)
///    is refused unless the first-party key signed the package
///    ([ReservedPluginId]), whatever the source and whether or not the plugin
///    is installed. Ids that cannot be read refuse every package that is not
///    first-party ([InstallFailure.reservedIdsUnreadable]).
/// 4. **Consent.** The [ConsentHook] gets an immutable [ConsentRequest].
///    Only [ConsentDecision.accept] continues; a decline, an exception, no
///    answer within the timeout, or cancellation is [InstallCancelled].
/// 5. **Commit**, under the root lock (see below): [Installed].
///
/// **Zero residue.** The install's staging directory is deleted on every
/// exit path (`finally`), including exceptions and cancellation. Before the
/// row commits, a failure deletes `plugins/<id>/` (safe: under the lock
/// with no row for the id, everything there is residue), and the database
/// transaction writes the row and the pin together or not at all. Nothing
/// else is written: no storage, settings or logs exist for a plugin that
/// never ran.
///
/// **Commit order and crash recovery.** Under the root lock:
///
/// 1. no `plugin_installs` row for the id, or [InstallConflict]; no pending
///    removal of it, or [RemovalPending];
/// 2. id and version re-checked as path segments; no other entry of
///    `plugins/` equal to the id ignoring case, or [InstallPathCollision];
///    then [PluginInstaller.wipeLeftoverSecrets] deletes what the platform
///    keychain still holds under the id (iOS keeps it when the app is
///    deleted), or [InstallFailure.leftoverSecrets]. Only here, where the id
///    is known not to be installed: an update never wipes;
/// 3. `plugins/<id>/` removed if present (residue) and created fresh (0700);
/// 4. every staged file fsynced (`RandomAccessFile.flush`), then the staged
///    directory renamed to `plugins/<id>/<version>/` (one atomic rename on
///    one volume);
/// 5. the committed directory re-listed and re-hashed: exactly the staged
///    files, regular files only, each with the hash the reader recorded
///    ([InstallFailure.filesChanged] otherwise);
/// 6. one database transaction inserts the row and commits the pin
///    (`TrustStore.commit` runs as a nested transaction, a savepoint, so a
///    [PinConflictException] rolls back the row too).
///
/// The row is the commit point: a plugin is loaded only from its row
/// (`InstalledPluginStore`). A crash before step 6 commits leaves files
/// without a row, which [PluginInstaller.recover] deletes at the next start
/// (old state). A crash after it leaves the complete new state. `dart:io`
/// cannot fsync a directory, so after a power loss right after commit the
/// rename might not be durable while the row is: recovery then reports the
/// row as damaged (its directory is missing), the plugin is not loaded and
/// reinstall is offered; a half-installed plugin can never be loaded because
/// every load re-hashes the files against the row.
///
/// **Concurrency.** One lock per root directory, shared by every installer
/// in the isolate, covers staging-directory creation, commit and recovery.
/// Staging, validation and consent run outside it, so installs of different
/// ids proceed independently and only their short commits are serialised.
/// Of two installs of one id, the first to commit wins and the other gets
/// [InstallConflict]. The app must use one isolate for installs.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../trust/first_party_keys.dart';
import '../trust/trust_store.dart';
import 'archive_reader.dart';
import 'consent_request.dart';
import 'install_layout.dart';
import 'install_outcome.dart';
import 'install_source.dart';
import 'installed_plugins.dart';
import 'manifest_link.dart';
import 'package_fetch.dart';
import 'package_integrity.dart';
import 'package_verifier.dart';
import 'publisher_keys.dart';
import 'rotation_source.dart';
import 'store_policy.dart';
import 'unpacked_source.dart' show UnpackedStagingCancelled;
import 'unpacked_validation.dart';

/// Whether a package whose bundle hashes to [bundleSha256] is revoked (the
/// shipped revocation list of task 5.3 lists package hashes as well as
/// keys; revoked keys are the trust store's `isRevoked`).
typedef PackageRevocationCheck = bool Function(String bundleSha256);

/// Whether plugin [pluginId] at [version] is revoked by an id entry of the
/// revocation list (every version, or that one), task 5.11: a revoked
/// plugin is neither updated to a revoked version nor reinstalled with a
/// rebuilt bundle. Ids of unsigned packages are not authenticated, so this
/// over-blocks rather than under-blocks, as the list format says.
typedef PluginRevocationCheck = bool Function(
  String pluginId,
  SemanticVersion version,
);

/// The plugin ids only the first-party key may publish: every id of the app's
/// bundled index (`BundledPluginCatalog.reservedIds`). May throw when the
/// index cannot be read.
typedef ReservedPluginIds = Future<Set<String>> Function();

/// Deletes every secure-storage entry left under the id of [manifest], which
/// is about to be installed afresh (open-store-plugins design D6). Throws
/// when an entry could not be deleted; the install then fails.
typedef LeftoverSecretsWipe = Future<void> Function(PluginManifest manifest);

/// Observes each stage before it runs (audit logging and tests). The
/// install waits for the returned future; an exception aborts the install
/// like any other failure, with everything not yet committed removed.
typedef InstallStageObserver = Future<void> Function(InstallStage stage);

/// Takes over a package whose id is already installed (the update path,
/// task 5.6). Runs while the verified package is still staged; the
/// installer removes the staging afterwards unless the handler moved it.
typedef UpdateHandler = Future<InstallOutcome> Function(UpdateCandidate c);

/// A verified package for an installed id, handed to the [UpdateHandler].
final class UpdateCandidate {
  const UpdateCandidate({
    required this.installed,
    required this.package,
    required this.trust,
    required this.decision,
    required this.source,
    required this.consent,
    required this.cancellation,
  });

  /// The installed plugin.
  final InstalledPlugin installed;

  /// The offered package, verified and still staged.
  final VerifiedPackage package;

  /// The offered package's trust level.
  final TrustLevel trust;

  /// The pin decision (accepted; refusals never reach the handler).
  final PinAccepted decision;

  final InstallSource source;
  final ConsentHook consent;
  final InstallCancellation cancellation;
}

/// Lets the caller cancel an install. Cancellation is honoured until the
/// commit starts renaming files; after that the install completes.
final class InstallCancellation {
  final _done = Completer<void>();

  /// Cancels the install (idempotent).
  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  bool get isCancelled => _done.isCompleted;

  /// Completes when [cancel] is called.
  Future<void> get whenCancelled => _done.future;
}

/// What [PluginInstaller.recover] did.
final class RecoveryReport {
  RecoveryReport({
    required List<String> removed,
    required List<String> damaged,
    required List<String> orphanPins,
  }) : removed = List.unmodifiable(removed),
       damaged = List.unmodifiable(damaged),
       orphanPins = List.unmodifiable(orphanPins);

  /// Entries deleted, relative to the root with `/` separators: leftover
  /// staging directories and directories under `plugins/` without a row.
  final List<String> removed;

  /// Installed plugin ids whose row is invalid or whose directory is
  /// missing: `damaged`, not loaded, reinstall offered.
  final List<String> damaged;

  /// Plugin ids with a key pin but no install row (reported, never deleted:
  /// a pin only ever protects).
  final List<String> orphanPins;

  bool get isClean => removed.isEmpty && damaged.isEmpty && orphanPins.isEmpty;

  @override
  String toString() =>
      'RecoveryReport(removed: $removed, damaged: $damaged, '
      'orphanPins: $orphanPins)';
}

/// Installs plugin packages into an injected root directory and the library
/// database (feature `plugin` at version 5 or later).
final class PluginInstaller {
  /// [root] must exist. [storeSafe] defaults to the compile-time
  /// [golpoStoreSafe]; `true` forces safe mode in an open build (tests), and
  /// `false` never relaxes a store build ([resolveStoreSafe]).
  PluginInstaller({
    required LibraryDatabase db,
    required this.trustStore,
    required Directory root,
    bool? storeSafe,
    DateTime Function()? clock,
    this.hostApi = hostSupportedApi,
    this.consentTimeout = installConsentTimeout,
    this.isPackageRevoked,
    this.isPluginRevoked,
    this.reservedIds,
    this.wipeLeftoverSecrets,
    this.onUpdate,
    this.onStage,
  }) : storeSafe = resolveStoreSafe(storeSafe),
       _db = db,
       layout = InstallLayout(root),
       installed = InstalledPluginStore(db),
       _clock = clock ?? DateTime.now {
    _state = _rootStates.putIfAbsent(layout.root.path, _RootState.new);
  }

  final LibraryDatabase _db;

  /// Pins and the first-party keys.
  final TrustStore trustStore;

  /// The directories under the root.
  final InstallLayout layout;

  /// The install records.
  final InstalledPluginStore installed;

  /// App Store-safe mode: only bundled, first-party packages.
  final bool storeSafe;

  /// The plugin API the host supports.
  final HostApiSupport hostApi;

  final DateTime Function() _clock;

  /// How long the consent hook may take before the install is cancelled.
  final Duration consentTimeout;

  /// Revoked package hashes (task 5.3); null: none.
  final PackageRevocationCheck? isPackageRevoked;

  /// Revoked plugin ids and versions (task 5.11); null: none.
  final PluginRevocationCheck? isPluginRevoked;

  /// The ids only a first-party package may use; null: none.
  final ReservedPluginIds? reservedIds;

  /// Run before a fresh install writes anything, never before an update;
  /// null: nothing is wiped (an installer without secure storage).
  final LeftoverSecretsWipe? wipeLeftoverSecrets;

  /// The update path for an installed id (task 5.6); null: the install
  /// returns [AlreadyInstalled].
  final UpdateHandler? onUpdate;

  /// Stage observer (audit logging, tests).
  final InstallStageObserver? onStage;
  late final _RootState _state;

  /// Installs the package from [source], asking [consent] before anything
  /// is committed.
  Future<InstallOutcome> install(
    InstallSource source, {
    required ConsentHook consent,
    InstallCancellation? cancellation,
  }) async {
    final cancel = cancellation ?? InstallCancellation();
    if (!isInstallSourceAllowed(source.kind, storeSafe: storeSafe)) {
      return SourceNotAllowed(source.kind);
    }
    var stage = InstallStage.staging;
    Directory? stagingRoot;
    try {
      await _enter(stage);
      if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
      final root = await _state.lock.run(() async {
        await layout.ensure();
        final dir = await layout.stagingDir.createTemp('install-');
        _state.activeStaging.add(dir.path);
        return dir;
      });
      stagingRoot = root;

      final StagedPackage staged;
      try {
        staged = source is StagingInstallSource
            ? await source.stage(root, cancel)
            : await ArchiveReader(stagingBase: root)
                  .readStream(_guarded(source.open(), cancel));
      } on PackageException catch (e) {
        return PackageInvalid(
          e.errors,
          unpacked: source is StagingInstallSource,
        );
      } on PackageFetchException catch (e) {
        if (e.failure == PackageFetchFailure.tooLarge) {
          return PackageInvalid(const [
            PackageError(
              PackageErrorCode.packageTooLarge,
              detail: 'the download exceeded the package size limit',
            ),
          ]);
        }
        return PackageDownloadRefused(e.failure);
      } on _Cancelled {
        return InstallCancelled(_cancelled, stage);
      } on UnpackedStagingCancelled {
        return InstallCancelled(_cancelled, stage);
      } on _SourceUnreadable {
        return PackageInvalid(const [
          PackageError(
            PackageErrorCode.packageUnreadable,
            detail: 'the package source could not be read',
          ),
        ]);
      }

      stage = InstallStage.validating;
      await _enter(stage);
      if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
      final VerifiedPackage verified;
      try {
        verified = source is StagingInstallSource
            // An unpacked staging only gets through its validator (the same
            // verifier, plus its own safe-mode and API checks; design D15).
            ? (await UnpackedPackageValidator(
                keyring: trustStore.firstParty.keyring,
                hostApi: hostApi,
                storeSafe: storeSafe,
              ).validate(staged)).package
            : await PackageVerifier(keyring: trustStore.firstParty.keyring)
                  .verify(staged);
      } on PackageException catch (e) {
        if (e.errors.first.code
            case PackageErrorCode.packageApiTooNew ||
                PackageErrorCode.packageApiUnsupported) {
          return ApiIncompatibleRefused(e.errors.first);
        }
        return PackageInvalid(
          e.errors,
          unpacked: source is StagingInstallSource,
        );
      }
      final manifest = verified.manifest;
      if (checkApiCompatibility(manifest.apiVersion, host: hostApi)
          case ApiIncompatible(:final error)) {
        return ApiIncompatibleRefused(error);
      }
      final version = manifest.version.toString();
      if (_pathProblem(manifest.id, version) case final refused?) {
        return refused;
      }
      final trust = classifyPackageTrust(verified.trust, trustStore.firstParty);
      if (!isTrustAllowed(trust, storeSafe: storeSafe)) {
        return TrustNotAllowed(trust);
      }
      if ((isPackageRevoked?.call(verified.hashes.bundle) ?? false) ||
          (isPluginRevoked?.call(manifest.id, manifest.version) ?? false)) {
        return PackageRevoked(verified.hashes.bundle);
      }

      stage = InstallStage.trust;
      await _enter(stage);
      if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
      final PinAccepted decision;
      final InstalledPlugin? existing;
      try {
        switch (await trustStore.evaluatePackage(
          verified,
          rotationStatements: rotationStatementsOf(source),
        )) {
          case final PinRefused refused:
            return PublisherRefused(refused);
          case final PinAccepted accepted:
            decision = accepted;
        }
        existing = await installed.byId(manifest.id);
      } on TrustStoreCorruptionException {
        return InstallFailed(InstallFailure.corruptRecord, stage);
      } on InstalledPluginCorruptionException {
        return InstallFailed(InstallFailure.corruptRecord, stage);
      }
      if (trust != TrustLevel.firstParty && reservedIds != null) {
        final Set<String> reserved;
        try {
          reserved = await reservedIds!();
        } on Object {
          return InstallFailed(InstallFailure.reservedIdsUnreadable, stage);
        }
        if (reserved.contains(manifest.id)) {
          return ReservedPluginId(manifest.id);
        }
      }
      // A pending removal still owns the id's leftovers: neither a fresh
      // install (it would inherit them) nor an update (task 5.30).
      if (await layout.isRemovalPending(manifest.id)) {
        return RemovalPending(manifest.id);
      }
      if (existing != null) {
        final handler = onUpdate;
        if (handler == null) {
          return AlreadyInstalled(
            installed: existing,
            decision: decision,
            packageVersion: manifest.version,
          );
        }
        return await handler(
          UpdateCandidate(
            installed: existing,
            package: verified,
            trust: trust,
            decision: decision,
            source: source,
            consent: consent,
            cancellation: cancel,
          ),
        );
      }

      stage = InstallStage.consent;
      await _enter(stage);
      if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
      final request = ConsentRequest.of(
        manifest: manifest,
        trust: trust,
        signer: verified.trust.publisherKey,
        source: source,
      );
      final declined = await _askConsent(consent, request, cancel);
      if (declined != null) return InstallCancelled(declined, stage);

      stage = InstallStage.committing;
      await _enter(stage);
      if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
      return await _state.lock.run(
        () => _commit(
          verified: verified,
          version: version,
          trust: trust,
          decision: decision,
          source: source,
          cancel: cancel,
        ),
      );
    } on FileSystemException {
      return InstallFailed(InstallFailure.storage, stage);
    } finally {
      if (stagingRoot != null) {
        _state.activeStaging.remove(stagingRoot.path);
        await _deleteQuietly(stagingRoot.path);
      }
    }
  }

  /// Startup recovery (run before any install): deletes leftover staging
  /// directories, every entry under `plugins/` that is not the directory of
  /// a recorded id, and every version directory other than the recorded
  /// one; reports rows whose directory is missing (or that are invalid) as
  /// damaged and pins without a row. Never deletes a row or a pin.
  Future<RecoveryReport> recover() => _state.lock.run(() async {
    await layout.ensure();
    final removed = <String>[];
    final staging = await layout.stagingDir.list(followLinks: false).toList();
    for (final entry in staging) {
      if (_state.activeStaging.contains(entry.path)) continue;
      await deleteEntry(entry.path);
      removed.add('$stagingDirectoryName/${baseNameOf(entry.path)}');
    }

    final rows = await installed.idsAndVersions();
    final versionOf = {for (final (id, version) in rows) id: version};
    final plugins = await layout.pluginsDir.list(followLinks: false).toList();
    for (final entry in plugins) {
      final name = baseNameOf(entry.path);
      final version = versionOf[name];
      final type = await FileSystemEntity.type(entry.path, followLinks: false);
      if (version == null ||
          installPathSegmentProblem(name) != null ||
          type != FileSystemEntityType.directory) {
        await deleteEntry(entry.path);
        removed.add('$pluginsDirectoryName/$name');
        continue;
      }
      final children = await Directory(entry.path)
          .list(followLinks: false)
          .toList();
      for (final child in children) {
        final childName = baseNameOf(child.path);
        if (childName == version) continue;
        await deleteEntry(child.path);
        removed.add('$pluginsDirectoryName/$name/$childName');
      }
    }

    final damaged = <String>[];
    for (final (id, version) in rows) {
      if (installPathSegmentProblem(id) != null ||
          installPathSegmentProblem(version) != null) {
        damaged.add(id);
        continue;
      }
      final type = await FileSystemEntity.type(
        layout.versionDir(id, version).path,
        followLinks: false,
      );
      if (type != FileSystemEntityType.directory) damaged.add(id);
    }
    damaged.sort();

    final orphans = await _db
        .customSelect(
          'SELECT plugin_id FROM plugin_key_pins WHERE plugin_id NOT IN '
          '(SELECT plugin_id FROM plugin_installs) ORDER BY plugin_id',
        )
        .get();
    return RecoveryReport(
      removed: removed..sort(),
      damaged: damaged,
      orphanPins: [for (final r in orphans) r.read<String>('plugin_id')],
    );
  });

  /// Runs [body] under this root's install lock, the one install commits
  /// and [recover] take (the update path, task 5.6, commits under it).
  Future<T> underRootLock<T>(Future<T> Function() body) =>
      _state.lock.run(body);

  /// Whether [target] holds exactly [verified]'s staged files with their
  /// recorded hashes (the update path's post-rename check).
  Future<bool> committedFilesMatch(
    Directory target,
    VerifiedPackage verified,
  ) => _committedFilesMatch(target, verified);

  /// Asks [hook] with this installer's consent timeout; null when accepted,
  /// otherwise why not (the update path's consent).
  Future<InstallCancelReason?> askConsent(
    ConsentHook hook,
    ConsentRequest request,
    InstallCancellation cancel,
  ) => _askConsent(hook, request, cancel);

  Future<InstallOutcome> _commit({
    required VerifiedPackage verified,
    required String version,
    required TrustLevel trust,
    required PinAccepted decision,
    required InstallSource source,
    required InstallCancellation cancel,
  }) async {
    final manifest = verified.manifest;
    final id = manifest.id;
    var stage = InstallStage.committing;
    if (cancel.isCancelled) return InstallCancelled(_cancelled, stage);
    if (await installed.contains(id)) return InstallConflict(id);
    // Re-checked at the file-system boundary, whatever validated them before.
    if (_pathProblem(id, version) case final refused?) return refused;
    // Re-checked under the lock a removal takes to write its tombstone.
    if (await layout.isRemovalPending(id)) return RemovalPending(id);

    await layout.ensure();
    final lowerId = id.toLowerCase();
    final names = await layout.pluginsDir
        .list(followLinks: false)
        .map((e) => baseNameOf(e.path))
        .toList();
    for (final name in names) {
      if (name != id && name.toLowerCase() == lowerId) {
        return InstallPathCollision(name);
      }
    }

    try {
      await wipeLeftoverSecrets?.call(manifest);
    } on Object {
      return InstallFailed(InstallFailure.leftoverSecrets, stage);
    }

    final pluginDir = layout.pluginDir(id);
    final target = layout.versionDir(id, version);
    final staged = verified.staged;
    var committed = false;
    try {
      // The lock is held and no row exists for the id, so anything at
      // plugins/<id> is residue of an interrupted install.
      await deleteEntry(pluginDir.path);
      await ensurePrivateDirectory(pluginDir);
      stage = InstallStage.targetPrepared;
      await _enter(stage);

      for (final file in staged.files) {
        final handle = await File(file.path).open(mode: FileMode.append);
        try {
          await handle.flush();
        } finally {
          await handle.close();
        }
      }
      await staged.directory.rename(target.path);
      if (!await _committedFilesMatch(target, verified)) {
        return InstallFailed(InstallFailure.filesChanged, stage);
      }
      stage = InstallStage.filesMoved;
      await _enter(stage);

      final installedAt = _clock().toUtc();
      final icon = manifest.icon;
      try {
        await _db.transaction(() async {
          await _db.customInsert(
            insertInstallRowSql,
            variables: installRowValues(
              pluginId: id,
              version: version,
              trust: trust,
              keyId: verified.trust.publisherKey?.keyId,
              sourceKind: source.kind,
              sourceValue: source.origin,
              installedAt: installedAt,
              enabled: true,
              canonicalManifest: utf8.decode(verified.canonicalManifest),
              manifestSha256: staged.manifest.sha256,
              bundleFile: manifest.bundle.file,
              bundleSha256: verified.hashes.bundle,
              iconFile: icon?.file,
              iconSha256: verified.hashes.icon,
              sourceUnpacked: source is StagingInstallSource,
            ),
            updates: const {},
          );
          await trustStore.commit(decision);
        });
      } on PinConflictException {
        return InstallConflict(id);
      } on Exception {
        // A constraint violation means another writer recorded the id.
        if (await installed.contains(id)) return InstallConflict(id);
        rethrow;
      }
      committed = true;
      stage = InstallStage.recorded;
      final record = await installed.byId(id);
      await _enter(stage);
      return Installed(record!);
    } on FileSystemException {
      return InstallFailed(InstallFailure.storage, stage);
    } finally {
      if (!committed) await _deleteQuietly(pluginDir.path);
    }
  }

  /// Whether [target] holds exactly the staged files, each a regular file
  /// with the hash the archive reader recorded while staging it.
  Future<bool> _committedFilesMatch(
    Directory target,
    VerifiedPackage verified,
  ) async {
    final expected = {for (final f in verified.staged.files) f.name: f.sha256};
    if (verified.staged.bundle.sha256 != verified.hashes.bundle) return false;
    final entries = await target.list(followLinks: false).toList();
    if (entries.length != expected.length) return false;
    for (final entry in entries) {
      final name = baseNameOf(entry.path);
      final sha = expected[name];
      if (sha == null ||
          await FileSystemEntity.type(entry.path, followLinks: false) !=
              FileSystemEntityType.file) {
        return false;
      }
      final actual = await sha256OfFile(entry.path, maxBytes: maxArchiveBytes);
      if (!constantTimeEquals(actual, sha)) return false;
    }
    return true;
  }

  Future<void> _enter(InstallStage stage) async {
    final observer = onStage;
    if (observer != null) await observer(stage);
  }

  Future<InstallCancelReason?> _askConsent(
    ConsentHook hook,
    ConsentRequest request,
    InstallCancellation cancel,
  ) async {
    if (cancel.isCancelled) return InstallCancelReason.cancelled;
    final result = Completer<InstallCancelReason?>();
    void finish(InstallCancelReason? reason) {
      if (!result.isCompleted) result.complete(reason);
    }

    final timer = Timer(
      consentTimeout,
      () => finish(InstallCancelReason.timedOut),
    );
    unawaited(
      cancel.whenCancelled.then((_) => finish(InstallCancelReason.cancelled)),
    );
    unawaited(
      Future<ConsentDecision>.sync(() => hook(request)).then(
        (answer) => finish(
          answer == ConsentDecision.accept
              ? null
              : InstallCancelReason.declined,
        ),
        onError: (Object _) => finish(InstallCancelReason.consentFailed),
      ),
    );
    try {
      return await result.future;
    } finally {
      timer.cancel();
    }
  }
}

const _cancelled = InstallCancelReason.cancelled;

InstallRefused? _pathProblem(String id, String version) {
  if (installPathSegmentProblem(id) case final problem?) {
    return UnsafeInstallPath('id', problem);
  }
  if (installPathSegmentProblem(version) case final problem?) {
    return UnsafeInstallPath('version', problem);
  }
  return null;
}

/// [source] with cancellation checked before each chunk and read errors
/// told apart from staging errors.
Stream<List<int>> _guarded(
  Stream<List<int>> source,
  InstallCancellation cancel,
) async* {
  if (cancel.isCancelled) throw const _Cancelled();
  try {
    await for (final chunk in source) {
      if (cancel.isCancelled) throw const _Cancelled();
      yield chunk;
    }
  } on FileSystemException {
    throw const _SourceUnreadable();
  }
}

final class _Cancelled implements Exception {
  const _Cancelled();
}

final class _SourceUnreadable implements Exception {
  const _SourceUnreadable();
}

Future<void> _deleteQuietly(String path) async {
  try {
    await deleteEntry(path);
  } on FileSystemException {
    // Best effort; recover() removes what is left at the next start.
  }
}

/// Runs [body] under the root lock every installer of [layout]'s root takes
/// for its commits and recovery (plugin removal, task 5.9, uses it so it
/// cannot interleave with an install or update). Not re-entrant: [body] must
/// not call [PluginInstaller.install] or [PluginInstaller.recover].
Future<T> runUnderInstallLock<T>(
  InstallLayout layout,
  Future<T> Function() body,
) => _rootStates.putIfAbsent(layout.root.path, _RootState.new).lock.run(body);

/// Per-root state shared by every installer of one root in this isolate.
final class _RootState {
  final lock = _Lock();

  /// Staging directories of installs in progress (recover skips them).
  final activeStaging = <String>{};
}

final _rootStates = <String, _RootState>{};

/// A FIFO async mutex.
final class _Lock {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() body) {
    final previous = _tail;
    final released = Completer<void>();
    _tail = released.future;
    return previous.then((_) => body()).whenComplete(released.complete);
  }
}
