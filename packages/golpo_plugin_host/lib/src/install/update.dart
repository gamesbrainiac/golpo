/// The update path shared by bundled-version, link and same-id installs
/// (task 5.6 of add-plugin-runtime; design D6, D9, D14; plugin-management
/// spec, "Installing a plugin id that is already installed", "Updates with
/// permission re-consent", "Updates for plugins installed from a link",
/// "Bundled first-party plugins"; threat T10).
///
/// Every package whose id is installed reaches [PluginUpdater.handle] (the
/// installer's `onUpdate`) after the installer has verified it (archive,
/// manifest, hashes, signature, API version, policy, revoked bundle or plugin
/// version) and the trust store has compared its signer with the pin. Pin
/// refusals never get here: the installer returns them as `PublisherRefused`
/// (same-id install texts) and [PluginUpdater.update] turns them into
/// [UpdateRefused] (update texts).
///
/// **Rules, in order** (each refusal is a typed outcome, never an
/// exception, and leaves the installed plugin untouched and running):
///
/// 1. *Right plugin*: an update of plugin A ([PluginUpdater.update]) only
///    accepts a package whose id is A ([UpdateRefusal.otherPlugin]); a
///    package for an id that is not installed is never installed by an
///    update (its fresh-install consent is declined before it is shown).
/// 2. *Version*: the offered version must be strictly greater, by semantic
///    version precedence, than the version in the installed row (never
///    anything the package says about its predecessor). Lower is
///    [UpdateRefusal.downgrade]; equal precedence is
///    [UpdateRefusal.sameVersion], whatever the content (a changed package
///    must carry a new version; build metadata does not count, so
///    `1.2.0+2` does not update `1.2.0+1`). Pre-releases order below their
///    release (`1.3.0-beta.1` updates `1.2.0`, `1.3.0` updates
///    `1.3.0-beta.1`, not the other way round). A version equal to the
///    installed one ignoring letter case is [UpdateRefusal.versionCollision]
///    (one directory on a case-insensitive file system).
/// 3. *Pin* (decided by the trust store): [SamePublisher],
///    [RotatedPublisher] and [FirstPartySuccessor] continue with the
///    permission diff; [UnsignedReconsent] and [SignedReplacingUnsigned]
///    always ask for full consent with the "cannot confirm the same author"
///    warning (D14). A pin that disagrees with the installed row's signer is
///    a corrupt record (fail closed).
/// 4. *Consent*: asked when the pin needs full consent, when
///    [PermissionDiff.requiresConsent], and always for a same-id install
///    (spec, "Same key for an installed id": shown as an update of the
///    installed plugin). A first-party bundled update or an update the user
///    started with "Update" (an update check) with nothing to approve
///    commits without asking; a bundled package that is not first-party
///    always asks. A [BundledPluginSource] given to `installer.install` (the
///    bundled seeder) is a bundled update of the id its catalog entry names:
///    a package of another id is [UpdateRefusal.otherPlugin]. Decline, timeout, a throwing hook and cancellation are
///    `InstallCancelled` with nothing changed: the old version stays
///    installed, enabled and running, untouched. Nothing is remembered: the
///    design keeps no pending updates; the next update check or app launch
///    finds the newer version again.
/// 5. *Commit* (below), then the [PluginUpdateHook]s, then the old
///    version's directory is deleted.
///
/// **Commit order and crash recovery.** Under the installer's root lock:
///
/// 1. the row is re-read and must be the one the update was decided
///    against (same version and hashes), or `InstallConflict` (another
///    update or a removal won); a pending removal of the id (its
///    tombstone) is `RemovalPending`;
/// 2. every entry of `plugins/<id>/` other than the recorded version is
///    removed (residue of an interrupted update; `recover()` would remove
///    it too);
/// 3. the staged files are fsynced and the staged directory is renamed to
///    `plugins/<id>/<newVersion>/` ([UpdateStage.filesPlaced]); the result
///    is re-listed and re-hashed;
/// 4. one transaction updates the row, conditional on the old version and
///    hashes, and commits the pin (`TrustStore.commit`, check-and-set on
///    the pin revision); either failing rolls both back and the new
///    directory is removed ([UpdateStage.recorded] after it commits).
///
/// The row is the commit point and `recover()` keeps only the recorded
/// version directory. A crash before the transaction commits leaves the
/// old row with the old directory intact plus a new directory, which
/// recovery deletes: the old version, fully loadable. A crash after it
/// leaves the new row with the new directory complete (it was re-hashed
/// before the row was written) plus the old directory, which recovery
/// deletes: the new version, fully loadable. The rename is atomic, so no
/// state has half a directory. Outside the lock, the hooks run (the old
/// runtime is replaced); then, under the lock again, the old directory is
/// deleted if the row no longer records it.
///
/// **Data across an update.** Plugin storage, secure storage, cookies,
/// settings values, logs and the account state are keyed by plugin id and
/// are kept by every update that is applied: for [SamePublisher],
/// [RotatedPublisher] (signed by a key the pinned key named) and
/// [FirstPartySuccessor] (the app ships the new key) because the publisher
/// is the same; for [UnsignedReconsent] and [SignedReplacingUnsigned]
/// because design D14 keeps "the data of the installed plugin ... only after
/// that consent" (the full consent screen with the same-author warning).
/// Nothing is wiped by an update; a refused or cancelled update never
/// touches data. One thing is not data of the plugin and ends when the signing
/// key changes, or when the new version has none: the user's choice of any
/// website (allow-any-host design D12). Removal (task 5.9) is the only wipe, and a removed id is a
/// fresh install that inherits nothing.
///
/// **Running code.** The runtime of the old version is replaced through the
/// hooks ([PluginUpdateHook.replaceRuntime] calls `PluginScheduler.replace`
/// with the new bundle): calls queued for the old version fail with
/// `PluginReplaced`, a call already running finishes on the old runtime,
/// which keeps the host members it was created with (old code never gets new
/// permissions), and every later call runs the new version (new code never
/// runs with the old grant). Anything else derived from the manifest by
/// plugin id (the gateway's allowlist, the per-plugin fetch client, the
/// sign-in service's `SignInDomains`) must be rebuilt from the new record by
/// a hook ([PluginUpdateEvent.diff] says what changed).
///
/// **Concurrency.** Two updates (or an update and a removal) of one id:
/// the commits are serialised by the root lock, the row is compared and the
/// pin is checked-and-set, so exactly one wins and the other gets
/// `InstallConflict` with nothing of it kept.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import '../runtime/plugin_runtime.dart';
import '../runtime/plugin_scheduler.dart';
import '../trust/trust_store.dart';
import 'bundled_plugins.dart' show BundledPluginSource;
import 'consent_request.dart';
import 'install_layout.dart';
import 'install_outcome.dart';
import 'install_source.dart';
import 'installed_plugins.dart';
import 'installer.dart';
import 'manifest_link.dart' show StagingInstallSource;
import 'permission_diff.dart';
import 'publisher_keys.dart' show TrustLevel;

/// What started an update (it decides whether a no-change update asks and
/// which refusal texts apply).
enum UpdateTrigger {
  /// A package installed by hand (file, link, QR code) whose id is already
  /// installed. Always shown as an update before it is applied.
  sameIdInstall,

  /// The user tapped Update after an update check of a link-installed
  /// plugin (task 5.14).
  updateCheck,

  /// A newer bundled version after an app update (task 5.5).
  bundled,
}

/// The stages of an update, in order ([PluginUpdater.onStage]).
enum UpdateStage {
  /// Version and pin rules, permission diff.
  checking,

  /// Waiting for the consent hook (only when consent is asked).
  consent,

  /// About to commit (the last point at which cancellation is honoured).
  committing,

  /// Commit: the new files are at `plugins/<id>/<newVersion>/`, the row
  /// still records the old version.
  filesPlaced,

  /// Commit: the row and the pin record the new version.
  recorded,

  /// The after-commit hooks ran.
  hooksRun,

  /// The old version's directory was removed.
  previousRemoved,
}

/// Observes each update stage before it runs (audit logging, tests). An
/// exception aborts the update like any other failure.
typedef UpdateStageObserver = Future<void> Function(UpdateStage stage);

/// What an update would do ([PluginUpdater.preview]).
final class UpdatePreview {
  const UpdatePreview({
    required this.installedVersion,
    required this.offeredVersion,
    required this.diff,
    required this.fullConsent,
  });

  /// The version installed now.
  final String installedVersion;

  /// The offered package's manifest version, newer than [installedVersion].
  final String offeredVersion;

  /// What the update adds and removes.
  final PermissionDiff diff;

  /// Whether Update opens the full consent screen with the same-author
  /// warning (the installed plugin or the update is unsigned).
  final bool fullConsent;
}

/// The result of [PluginUpdater.preview].
final class UpdatePreviewReport {
  const UpdatePreviewReport(this.preview, this.outcome);

  /// What the update would do, or null when the package would not be offered
  /// as an update.
  final UpdatePreview? preview;

  /// The update path's outcome: a refusal or failure when [preview] is null,
  /// otherwise the cancellation that stopped the run before consent.
  final InstallOutcome outcome;
}

/// An applied update, as the after-commit hooks see it.
final class PluginUpdateEvent {
  const PluginUpdateEvent({
    required this.previous,
    required this.plugin,
    required this.bundle,
    required this.diff,
  });

  /// The record that was replaced.
  final InstalledPlugin previous;

  /// The record now installed.
  final InstalledPlugin plugin;

  /// The scheduler's view of the new version.
  final PluginBundle bundle;

  /// What changed.
  final PermissionDiff diff;

  String get pluginId => plugin.pluginId;
}

/// Something that must follow an applied update: replacing the running
/// runtime, rebuilding what is derived from the old manifest. [name] is
/// host-made and shown in reports; [apply] may throw (the update stays
/// committed and the name is listed in `Updated.failedHooks`).
final class PluginUpdateHook {
  const PluginUpdateHook(this.name, this.apply);

  /// Replaces [scheduler]'s runtime of the plugin, if it is registered
  /// (enabled), with the new bundle; a disabled plugin is registered from
  /// the new row when it is enabled again.
  factory PluginUpdateHook.replaceRuntime(PluginScheduler scheduler) =>
      PluginUpdateHook('runtime', (event) async {
        if (scheduler.pluginIds.contains(event.pluginId)) {
          await scheduler.replace(event.bundle);
        }
      });

  final String name;
  final Future<void> Function(PluginUpdateEvent event) apply;
}

/// The update path, and the installer that hands it packages of installed
/// ids. Use [installer] for every install, so a same-id install is always
/// an update, and [update] for updates found by an update check or shipped
/// in the app.
final class PluginUpdater {
  /// The parameters are the installer's ([PluginInstaller]); [hooks] run
  /// after each applied update, in order.
  PluginUpdater({
    required LibraryDatabase db,
    required this.trustStore,
    required Directory root,
    DateTime Function()? clock,
    HostApiSupport hostApi = hostSupportedApi,
    Duration consentTimeout = installConsentTimeout,
    PackageRevocationCheck? isPackageRevoked,
    PluginRevocationCheck? isPluginRevoked,
    ReservedPluginIds? reservedIds,
    LeftoverSecretsWipe? wipeLeftoverSecrets,
    InstallStageObserver? onInstallStage,
    List<PluginUpdateHook> hooks = const [],
    this.onStage,
  }) : _db = db,
       _clock = clock ?? DateTime.now,
       hooks = List.unmodifiable(hooks) {
    installer = PluginInstaller(
      db: db,
      trustStore: trustStore,
      root: root,
      clock: _clock,
      hostApi: hostApi,
      consentTimeout: consentTimeout,
      isPackageRevoked: isPackageRevoked,
      isPluginRevoked: isPluginRevoked,
      reservedIds: reservedIds,
      wipeLeftoverSecrets: wipeLeftoverSecrets,
      onUpdate: handle,
      onStage: onInstallStage,
    );
  }

  final LibraryDatabase _db;
  final DateTime Function() _clock;

  /// Pins and the first-party keys (shared with [installer]).
  final TrustStore trustStore;

  /// The installer, with this updater as its update path.
  late final PluginInstaller installer;

  /// Run after each applied update, in order, each even if an earlier one
  /// threw.
  final List<PluginUpdateHook> hooks;

  /// Stage observer (audit logging, tests).
  final UpdateStageObserver? onStage;

  final _contexts = Expando<_UpdateContext>('update context');

  InstallLayout get _layout => installer.layout;

  /// Updates installed plugin [pluginId] to the package from [source]
  /// (an update check, task 5.14, or a newer bundled version, task 5.5).
  /// [consent] is asked when the update needs approval (see the library
  /// comment). Returns [Updated], an [UpdateRefused], or the installer's
  /// outcomes for an invalid package, a conflict, a cancellation or a
  /// failure; never installs a plugin that is not installed.
  Future<InstallOutcome> update(
    String pluginId,
    InstallSource source, {
    required ConsentHook consent,
    required UpdateTrigger trigger,
    InstallCancellation? cancellation,
  }) async => (await _run(
    pluginId,
    source,
    consent: consent,
    trigger: trigger,
    cancellation: cancellation,
    previewOnly: false,
  )).$1;

  /// What an update of [pluginId] to the package from [source] would do,
  /// without doing it (an update check, task 5.18): the package is
  /// downloaded and fully verified, the update rules run (right plugin,
  /// version, publisher key pin, permission diff), and the run stops before
  /// consent and commit. [UpdatePreviewReport.preview] is set when the
  /// package would be offered as an update; otherwise
  /// [UpdatePreviewReport.outcome] says why not ([UpdateRefused], an invalid
  /// package, a failed download, ...). Nothing is installed, asked or kept.
  Future<UpdatePreviewReport> preview(
    String pluginId,
    InstallSource source,
  ) async {
    final (outcome, context) = await _run(
      pluginId,
      source,
      consent: (_) async => ConsentDecision.decline,
      trigger: UpdateTrigger.updateCheck,
      previewOnly: true,
    );
    return UpdatePreviewReport(context?.preview, outcome);
  }

  Future<(InstallOutcome, _UpdateContext?)> _run(
    String pluginId,
    InstallSource source, {
    required ConsentHook consent,
    required UpdateTrigger trigger,
    required bool previewOnly,
    InstallCancellation? cancellation,
  }) async {
    if (trigger == UpdateTrigger.sameIdInstall) {
      throw ArgumentError.value(
        trigger,
        'trigger',
        'same-id installs go through installer.install',
      );
    }
    if (!await installer.installed.contains(pluginId)) {
      return (
        UpdateRefused(UpdateRefusal.notInstalled, pluginId: pluginId),
        null,
      );
    }
    final inner = InstallCancellation();
    if (cancellation != null) {
      if (cancellation.isCancelled) inner.cancel();
      unawaited(cancellation.whenCancelled.then((_) => inner.cancel()));
    }
    final context = _UpdateContext(pluginId, trigger)
      ..previewOnly = previewOnly;
    _contexts[inner] = context;
    final outcome = await installer.install(
      source,
      consent: (request) async {
        if (request.update == null) {
          // A fresh install: the package's id is not installed. An update
          // never installs a new plugin.
          context.blockedFreshInstallOf = request.pluginId;
          return ConsentDecision.decline;
        }
        return consent(request);
      },
      cancellation: inner,
    );
    final blocked = context.blockedFreshInstallOf;
    if (outcome is InstallCancelled && blocked != null) {
      return (
        UpdateRefused(
          blocked == pluginId
              ? UpdateRefusal.notInstalled
              : UpdateRefusal.otherPlugin,
          pluginId: pluginId,
        ),
        context,
      );
    }
    if (outcome is PublisherRefused) {
      final pin = outcome.decision;
      return (
        UpdateRefused(
          pin.pluginId != pluginId
              ? UpdateRefusal.otherPlugin
              : switch (pin) {
                  UnsignedReplacingSigned() => UpdateRefusal.unsignedRelease,
                  DifferentPublisher() => UpdateRefusal.differentPublisher,
                  RevokedPublisher() => UpdateRefusal.revokedPublisher,
                },
          pluginId: pluginId,
          pin: pin,
        ),
        context,
      );
    }
    return (outcome, context);
  }

  /// The installer's `onUpdate`: applies the update rules to a verified
  /// package of an installed id (see the library comment).
  Future<InstallOutcome> handle(UpdateCandidate c) async {
    final context = _contexts[c.cancellation];
    // A bundled package handed to installer.install (the bundled seeder) is
    // a bundled update of the id its catalog entry names (task 5.30).
    final bundledId = switch (c.source) {
      final BundledPluginSource b => b.package.id,
      _ => null,
    };
    final trigger =
        context?.trigger ??
        (bundledId != null
            ? UpdateTrigger.bundled
            : UpdateTrigger.sameIdInstall);
    final expectedId = context?.pluginId ?? bundledId;
    final manifest = c.package.manifest;
    final installed = c.installed;
    final id = manifest.id;
    final newVersion = manifest.version.toString();
    UpdateRefused refuse(UpdateRefusal reason) => UpdateRefused(
      reason,
      pluginId: expectedId ?? id,
      installedVersion: installed.version,
      packageVersion: newVersion,
    );

    if (expectedId != null && id != expectedId) {
      // An update of A (an update check, or a bundled entry listed as A)
      // never replaces another installed plugin B.
      return refuse(UpdateRefusal.otherPlugin);
    }
    if (id != installed.pluginId) {
      throw StateError('update candidate for ${installed.pluginId} has $id');
    }
    await _enter(UpdateStage.checking);
    if (c.cancellation.isCancelled) {
      return const InstallCancelled(_cancelled, InstallStage.trust);
    }
    if (updateVersionRefusal(
          installed: installed.manifest.version,
          offered: manifest.version,
        )
        case final reason?) {
      return refuse(reason);
    }

    final decision = c.decision;
    final bool fullConsent;
    switch (decision) {
      case NewPin():
        // A row without a pin: the record is inconsistent (fail closed).
        return const InstallFailed(
          InstallFailure.corruptRecord,
          InstallStage.trust,
        );
      case SamePublisher() || RotatedPublisher() || FirstPartySuccessor():
        fullConsent = false;
      case UnsignedReconsent() || SignedReplacingUnsigned():
        fullConsent = true;
    }
    if (decision.pin?.key?.keyId != installed.signerKeyId) {
      // The pin and the row disagree about who signed the installed
      // version: neither can be trusted to decide (fail closed).
      return const InstallFailed(
        InstallFailure.corruptRecord,
        InstallStage.trust,
      );
    }

    final signer = c.package.trust.publisherKey;
    final diff = PermissionDiff.between(
      before: installed.manifest,
      after: manifest,
      trustBefore: installed.trust,
      trustAfter: c.trust,
      signerBefore: installed.signerKeyId,
      signerAfter: signer?.keyId,
    );
    if (context != null && context.previewOnly) {
      // An update check: everything is verified, nothing is asked or
      // committed, and the staged package is discarded by the installer.
      context.preview = UpdatePreview(
        installedVersion: installed.version,
        offeredVersion: newVersion,
        diff: diff,
        fullConsent: fullConsent,
      );
      return const InstallCancelled(_cancelled, InstallStage.consent);
    }
    final ask =
        fullConsent ||
        diff.requiresConsent ||
        trigger == UpdateTrigger.sameIdInstall ||
        // Only a first-party bundled version is applied without asking
        // (spec, "Newer bundled version after an app update").
        (trigger == UpdateTrigger.bundled && c.trust != TrustLevel.firstParty);
    if (ask) {
      await _enter(UpdateStage.consent);
      if (c.cancellation.isCancelled) {
        return const InstallCancelled(_cancelled, InstallStage.consent);
      }
      final request = ConsentRequest.forUpdate(
        manifest: manifest,
        trust: c.trust,
        signer: signer,
        source: c.source,
        update: UpdateConsentDetails(
          installedVersion: installed.version,
          diff: diff,
          fullConsent: fullConsent,
          anyWebsite: installed.anyWebsiteAfter(
            manifest,
            offeredKeyId: signer?.keyId,
          ),
        ),
      );
      final declined = await installer.askConsent(
        c.consent,
        request,
        c.cancellation,
      );
      if (declined != null) {
        return InstallCancelled(declined, InstallStage.consent);
      }
    }

    await _enter(UpdateStage.committing);
    if (c.cancellation.isCancelled) {
      return const InstallCancelled(_cancelled, InstallStage.committing);
    }
    final committed = await installer.underRootLock(
      () => _commit(c, decision, newVersion),
    );
    if (committed is! _Committed) return committed as InstallOutcome;
    final record = committed.record;

    final event = PluginUpdateEvent(
      previous: installed,
      plugin: record,
      bundle: record.toBundle(_layout),
      diff: diff,
    );
    final failed = <String>[];
    for (final hook in hooks) {
      try {
        await hook.apply(event);
      } on Object {
        failed.add(hook.name);
      }
    }
    await _enter(UpdateStage.hooksRun);

    final removed = await installer.underRootLock(
      () => _removePrevious(installed),
    );
    if (removed) await _enter(UpdateStage.previousRemoved);
    return Updated(
      previous: installed,
      plugin: record,
      diff: diff,
      consentAsked: ask,
      failedHooks: failed,
      previousFilesRemoved: removed,
    );
  }

  /// The commit, under the root lock: an [InstallOutcome] when it did not
  /// commit, otherwise [_Committed].
  Future<Object> _commit(
    UpdateCandidate c,
    PinAccepted decision,
    String newVersion,
  ) async {
    final installed = c.installed;
    final verified = c.package;
    final manifest = verified.manifest;
    final id = manifest.id;
    var stage = InstallStage.committing;
    if (c.cancellation.isCancelled) {
      return const InstallCancelled(_cancelled, InstallStage.committing);
    }
    final InstalledPlugin? current;
    try {
      current = await installer.installed.byId(id);
    } on InstalledPluginCorruptionException {
      return InstallFailed(InstallFailure.corruptRecord, stage);
    }
    if (current == null || !_sameRecord(current, installed)) {
      return InstallConflict(id);
    }
    // A removal that wrote its tombstone (under this lock) owns the id now.
    if (await _layout.isRemovalPending(id)) return RemovalPending(id);
    // Re-checked at the file-system boundary.
    if (installPathSegmentProblem(newVersion) case final problem?) {
      return UnsafeInstallPath('version', problem);
    }
    if (newVersion.toLowerCase() == installed.version.toLowerCase()) {
      return UpdateRefused(
        UpdateRefusal.versionCollision,
        pluginId: id,
        installedVersion: installed.version,
        packageVersion: newVersion,
      );
    }

    final pluginDir = _layout.pluginDir(id);
    final target = _layout.versionDir(id, newVersion);
    var recorded = false;
    try {
      await _layout.ensure();
      await ensurePrivateDirectory(pluginDir);
      // Under the lock, anything but the recorded version is residue of an
      // interrupted update (recover() would delete it too).
      await for (final entry in pluginDir.list(followLinks: false)) {
        if (baseNameOf(entry.path) != installed.version) {
          await deleteEntry(entry.path);
        }
      }
      stage = InstallStage.targetPrepared;

      final staged = verified.staged;
      for (final file in staged.files) {
        final handle = await File(file.path).open(mode: FileMode.append);
        try {
          await handle.flush();
        } finally {
          await handle.close();
        }
      }
      await staged.directory.rename(target.path);
      if (!await installer.committedFilesMatch(target, verified)) {
        return InstallFailed(InstallFailure.filesChanged, stage);
      }
      stage = InstallStage.filesMoved;
      await _enter(UpdateStage.filesPlaced);

      final icon = manifest.icon;
      try {
        await _db.transaction(() async {
          final n = await _db.customUpdate(
            _updateRowSql,
            variables: [
              Variable<String>(newVersion),
              Variable<String>(trustWireName(c.trust)),
              Variable<String>(verified.trust.publisherKey?.keyId),
              Variable<String>(c.source.kind.wireName),
              Variable<String>(c.source.origin),
              Variable<int>(_clock().toUtc().microsecondsSinceEpoch),
              Variable<String>(utf8.decode(verified.canonicalManifest)),
              Variable<String>(staged.manifest.sha256),
              Variable<String>(manifest.bundle.file),
              Variable<String>(verified.hashes.bundle),
              Variable<String>(icon?.file),
              Variable<String>(verified.hashes.icon),
              Variable<int>(c.source is StagingInstallSource ? 1 : 0),
              Variable<String>(id),
              Variable<String>(installed.version),
              Variable<String>(installed.manifestSha256),
              Variable<String>(installed.bundleSha256),
            ],
            updates: const {},
          );
          if (n != 1) throw const _RowChanged();
          await trustStore.commit(decision);
          // The choice of any website is about the author (allow-any-host
          // design D12). Without a key nothing says it is the same one.
          if (!anyWebsiteChoiceStays(
            installedKeyId: installed.signerKeyId,
            offeredKeyId: verified.trust.publisherKey?.keyId,
          )) {
            await endAnyWebsiteChoice(_db, id);
          }
        });
      } on PinConflictException {
        return InstallConflict(id);
      } on _RowChanged {
        return InstallConflict(id);
      }
      recorded = true;
      stage = InstallStage.recorded;
      final InstalledPlugin? record;
      try {
        record = await installer.installed.byId(id);
      } on InstalledPluginCorruptionException {
        return InstallFailed(InstallFailure.corruptRecord, stage);
      }
      await _enter(UpdateStage.recorded);
      return _Committed(record!);
    } on FileSystemException {
      return InstallFailed(InstallFailure.storage, stage);
    } finally {
      if (!recorded) await _deleteQuietly(target.path);
    }
  }

  /// Deletes [previous]'s directory unless the row records it (under the
  /// root lock). Returns whether it is gone.
  Future<bool> _removePrevious(InstalledPlugin previous) async {
    try {
      final rows = await installer.installed.idsAndVersions();
      final recorded = {for (final (id, v) in rows) id: v};
      if (recorded[previous.pluginId] == previous.version) return false;
      await deleteEntry(previous.directory(_layout).path);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _enter(UpdateStage stage) async {
    final observer = onStage;
    if (observer != null) await observer(stage);
  }
}

/// Why [offered] may not replace [installed] (design D9 "downgrades are
/// refused"), or null when it is newer. Precedence follows semantic
/// versioning: build metadata is ignored, a pre-release orders below its
/// release.
UpdateRefusal? updateVersionRefusal({
  required SemanticVersion installed,
  required SemanticVersion offered,
}) {
  final c = offered.compareTo(installed);
  if (c < 0) return UpdateRefusal.downgrade;
  if (c == 0) return UpdateRefusal.sameVersion;
  if (offered.toString().toLowerCase() == installed.toString().toLowerCase()) {
    return UpdateRefusal.versionCollision;
  }
  return null;
}

const _cancelled = InstallCancelReason.cancelled;

/// Whether [a] and [b] are the same installed version (nothing replaced it
/// in between).
bool _sameRecord(InstalledPlugin a, InstalledPlugin b) =>
    a.version == b.version &&
    a.manifestSha256 == b.manifestSha256 &&
    a.bundleSha256 == b.bundleSha256 &&
    a.signerKeyId == b.signerKeyId;

/// The conditional row update of an applied update; `enabled` is kept.
const _updateRowSql =
    'UPDATE plugin_installs SET version = ?, trust = ?, key_id = ?, '
    'source_kind = ?, source_value = ?, installed_at_us = ?, '
    'manifest_json = ?, manifest_sha256 = ?, bundle_file = ?, '
    'bundle_sha256 = ?, icon_file = ?, icon_sha256 = ?, '
    'source_unpacked = ? '
    'WHERE plugin_id = ? AND version = ? AND manifest_sha256 = ? '
    'AND bundle_sha256 = ?';

final class _UpdateContext {
  _UpdateContext(this.pluginId, this.trigger);

  final String pluginId;
  final UpdateTrigger trigger;

  /// Set when the installer offered a fresh-install consent (the id of the
  /// package), which the update declined.
  String? blockedFreshInstallOf;

  /// Whether the update stops after its rules ([PluginUpdater.preview]).
  bool previewOnly = false;

  /// What the rules found, when [previewOnly].
  UpdatePreview? preview;
}

final class _Committed {
  const _Committed(this.record);
  final InstalledPlugin record;
}

final class _RowChanged implements Exception {
  const _RowChanged();
}

Future<void> _deleteQuietly(String path) async {
  try {
    await deleteEntry(path);
  } on FileSystemException {
    // Best effort; recover() removes what is left at the next start.
  }
}
