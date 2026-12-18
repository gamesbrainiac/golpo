/// Update checks for plugins installed from a repository or a package link
/// (task 5.18 of add-plugin-runtime; design D14; plugin-management spec,
/// "Updates for plugins installed from a link").
///
/// [LinkUpdateChecker.check] asks the update source stored for a plugin
/// (task 5.17) whether a newer version exists and returns the answer as
/// data ([UpdateCheckResult]). **A check never installs anything**: it
/// downloads the offered package, runs it through the update path's rules
/// without committing ([PluginUpdater.preview]: archive, manifest, hashes,
/// signature, publisher key pin, downgrade refusal, permission diff) and
/// reports [UpdateAvailable] with the version and the diff. Only
/// [LinkUpdateChecker.applyUpdate], called when the user taps Update, goes
/// on to the consent screen and the commit (the same rules again, because
/// the source is read afresh).
///
/// **When a check runs.**
///
/// * Plugins without an update source (installed from a file, bundled) and
///   plugins whose "Check for updates" flag is off are never contacted,
///   whoever asks, and neither is any plugin while the global switch
///   ([LinkUpdateChecker.checksEnabled]) is off. A check started by hand
///   ([UpdateCheckTrigger.byHand]) is the user asking; it still respects the
///   off switches, because "off" means no request to that source.
/// * A scheduled check ([UpdateCheckTrigger.scheduled]) runs at most once per
///   day ([updateCheckIntervalSeconds]) per plugin, measured by the injected
///   clock from the time of the last request (kept in `plugin_update_checks`, so a
///   restart does not reset it), and only when the device is on Wi-Fi
///   ([UpdateNetwork]). A check by hand ignores both.
/// * Every request that is made records the time first, so a source that is
///   down, offline or limiting requests is not asked again before the next
///   interval (a check by hand still can).
///
/// **Conditional requests.** After an answer that leaves the plugin up to
/// date, the `ETag` and `Last-Modified` of the answer are kept for the
/// installed version. The next check sends `If-None-Match` and
/// `If-Modified-Since`; a `304` means up to date without downloading
/// anything. Validators are dropped when an update is found (the plugin is
/// not up to date, so a `304` could hide it) and are never used for another
/// installed version.
///
/// **Requests.** Repository lookups go through [RepositoryResolver] and
/// package downloads through [PackageFetcher] (their redirect, address,
/// size and TLS rules); no token, cookie or account is ever sent. Offline,
/// a service limiting requests (403, 429) and server errors are
/// [UpdateCheckFailure.unavailable], marked quiet: nothing is shown to the
/// user.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'consent_request.dart';
import 'install_outcome.dart';
import 'install_source.dart';
import 'installed_plugins.dart';
import 'manifest_link.dart';
import 'package_fetch.dart';
import 'permission_diff.dart';
import 'repo_resolver.dart';
import 'update.dart';
import 'update_check_store.dart';

/// The one thing update checks need to know about the network: whether the
/// device is on Wi-Fi. The app supplies the real implementation (the
/// platform connectivity service) when it schedules the daily check; no task
/// of add-plugin-runtime does yet (5.20 only compiles the checker out of
/// store builds), so tests use a fake.
abstract interface class UpdateNetwork {
  /// Whether the device is connected through Wi-Fi (or another unmetered
  /// connection) right now.
  Future<bool> isOnWifi();
}

/// Who started a check.
enum UpdateCheckTrigger {
  /// The host's own schedule: throttled to once a day and Wi-Fi only.
  scheduled,

  /// The user chose "Check for updates": no throttle, any connection.
  byHand,
}

/// Why a plugin was not asked.
enum UpdateCheckSkip {
  /// No such installed plugin.
  notInstalled,

  /// Installed from a file or bundled: updates are installed by hand.
  noUpdateSource,

  /// The plugin's "Check for updates" flag, or the global switch, is off.
  checksTurnedOff,

  /// A scheduled check, and the plugin was asked less than a day ago.
  checkedRecently,

  /// A scheduled check, and the device is not on Wi-Fi.
  notOnWifi,

  /// App Store-safe build: update sources are never contacted (task 5.20).
  notInThisBuild,
}

/// Why a check gave no answer.
enum UpdateCheckFailure {
  /// Offline, the service limiting requests, a server error or a timeout:
  /// nothing is wrong with the plugin; try again later. Quiet.
  unavailable(
    'This plugin could not be checked for updates right now.',
    quiet: true,
  ),

  /// The repository has no release, or none with a package, or the link
  /// leads nowhere any more.
  noPackage('No plugin package was found at the update source.'),

  /// The release lists more than one package, so Golpo cannot tell which
  /// one is this plugin's update.
  severalPackages(
    'The latest release has more than one package. Install the update by '
    'hand.',
  ),

  /// The offered package is invalid or too large, or the stored update
  /// source cannot be used.
  invalidPackage('The update package could not be used.'),

  /// The package was refused by the update rules (a different publisher, an
  /// unsigned release of a signed plugin, ...). [CheckFailed.userMessage]
  /// carries the update path's text.
  refused('The update was refused.');

  const UpdateCheckFailure(this.userMessage, {this.quiet = false});

  /// Plain words for the user.
  final String userMessage;

  /// Whether the user is told nothing about it.
  final bool quiet;
}

/// The answer of one check.
sealed class UpdateCheckResult {
  const UpdateCheckResult(this.pluginId);

  final String pluginId;
}

/// A newer version is offered. Nothing is installed.
final class UpdateAvailable extends UpdateCheckResult {
  const UpdateAvailable(
    super.pluginId, {
    required this.installedVersion,
    required this.availableVersion,
    required this.diff,
    required this.fullConsent,
    required this.source,
  });

  final String installedVersion;

  /// The offered package's manifest version.
  final String availableVersion;

  /// What the update adds and removes.
  final PermissionDiff diff;

  /// Whether Update opens the full consent screen (unsigned plugin).
  final bool fullConsent;

  /// Where it was found.
  final UpdateSource source;

  @override
  String toString() =>
      'UpdateAvailable($pluginId $installedVersion -> $availableVersion)';
}

/// The plugin is at the newest version its source offers.
final class UpToDate extends UpdateCheckResult {
  const UpToDate(super.pluginId, {this.notModified = false});

  /// Whether the source answered `304 Not Modified`.
  final bool notModified;

  @override
  String toString() => 'UpToDate($pluginId)';
}

/// The check gave no answer.
final class CheckFailed extends UpdateCheckResult {
  const CheckFailed(super.pluginId, this.failure, {this._message});

  final UpdateCheckFailure failure;
  final String? _message;

  /// Plain words for the user.
  String get userMessage => _message ?? failure.userMessage;

  /// Whether nothing at all is shown to the user.
  bool get quiet => failure.quiet;

  @override
  String toString() => 'CheckFailed($pluginId ${failure.name})';
}

/// The plugin was not asked.
final class CheckSkipped extends UpdateCheckResult {
  const CheckSkipped(super.pluginId, this.reason);

  final UpdateCheckSkip reason;

  @override
  String toString() => 'CheckSkipped($pluginId ${reason.name})';
}

/// Checks link-installed plugins for newer versions.
final class LinkUpdateChecker {
  /// [updater] is the update path (its installer's store lists the
  /// plugins); [db] holds the check records. [fetcher] and [resolver] are
  /// the package and repository clients; [network] answers the Wi-Fi rule.
  /// [checksEnabled] is the global "check for updates" switch (default on).
  LinkUpdateChecker({
    required this._updater,
    required LibraryDatabase db,
    required this._fetcher,
    required this._resolver,
    required this._network,
    DateTime Function()? clock,
    FutureOr<bool> Function()? checksEnabled,
  }) : _store = UpdateCheckStore(db),
       _clock = clock ?? DateTime.now,
       checksEnabled = checksEnabled ?? (() => true);

  final PluginUpdater _updater;
  final UpdateCheckStore _store;
  final PackageFetcher _fetcher;
  final RepositoryResolver _resolver;
  final UpdateNetwork _network;
  final DateTime Function() _clock;

  /// The global "Check for updates" switch.
  final FutureOr<bool> Function() checksEnabled;

  /// The time between two scheduled checks of one plugin.
  static const Duration interval = Duration(
    seconds: updateCheckIntervalSeconds,
  );

  /// Checks every installed plugin that has an update source, one after the
  /// other. Plugins without one are reported as skipped.
  Future<List<UpdateCheckResult>> checkAll({
    UpdateCheckTrigger trigger = UpdateCheckTrigger.scheduled,
  }) async {
    // Task 5.20: a store build asks no update source (compiled out).
    if (golpoStoreSafe) return const [];
    final List<InstalledPlugin> plugins;
    try {
      plugins = await _updater.installer.installed.all();
    } on InstalledPluginCorruptionException {
      return const [];
    }
    return [
      for (final plugin in plugins)
        await check(plugin.pluginId, trigger: trigger),
    ];
  }

  /// Checks one plugin (see the library comment for when it asks).
  Future<UpdateCheckResult> check(
    String pluginId, {
    UpdateCheckTrigger trigger = UpdateCheckTrigger.scheduled,
  }) async {
    // Task 5.20: a store build asks no update source (compiled out).
    if (golpoStoreSafe) {
      return CheckSkipped(pluginId, UpdateCheckSkip.notInThisBuild);
    }
    final InstalledPlugin? plugin;
    try {
      plugin = await _updater.installer.installed.byId(pluginId);
    } on InstalledPluginCorruptionException {
      return CheckFailed(pluginId, UpdateCheckFailure.invalidPackage);
    }
    if (plugin == null) {
      return CheckSkipped(pluginId, UpdateCheckSkip.notInstalled);
    }
    final source = plugin.updateSource;
    if (source == null) {
      return CheckSkipped(pluginId, UpdateCheckSkip.noUpdateSource);
    }
    if (!plugin.updateChecks || !await checksEnabled()) {
      return CheckSkipped(pluginId, UpdateCheckSkip.checksTurnedOff);
    }

    final now = _clock();
    final record = await _store.read(pluginId);
    if (trigger == UpdateCheckTrigger.scheduled) {
      if (record != null && _isRecent(record.checkedAt, now)) {
        return CheckSkipped(pluginId, UpdateCheckSkip.checkedRecently);
      }
      if (!await _network.isOnWifi()) {
        return CheckSkipped(pluginId, UpdateCheckSkip.notOnWifi);
      }
    }

    // Validators only describe the version they were recorded for.
    final usable = record != null && record.forVersion == plugin.version;
    final etag = usable ? record.etag : null;
    final modified = usable ? record.lastModified : null;
    // The time is recorded before the request, so a crash or a slow source
    // does not make the next launch ask again.
    await _store.save(
      pluginId,
      checkedAt: now,
      forVersion: usable ? plugin.version : null,
      etag: etag,
      lastModified: modified,
    );

    final _Answer answer;
    try {
      answer = switch (source.kind) {
        InstallSourceKind.repo => await _askRepository(
          plugin,
          source,
          etag: etag,
        ),
        InstallSourceKind.url => await _askLink(
          plugin,
          source,
          etag: etag,
          lastModified: modified,
        ),
        InstallSourceKind.bundled || InstallSourceKind.file => _Answer(
          CheckSkipped(pluginId, UpdateCheckSkip.noUpdateSource),
        ),
      };
    } on RepositoryLookupException catch (e) {
      return CheckFailed(pluginId, switch (e.failure) {
        RepositoryLookupFailure.noPackage => UpdateCheckFailure.noPackage,
        RepositoryLookupFailure.unavailable => UpdateCheckFailure.unavailable,
      });
    } on PackageFetchException catch (e) {
      return CheckFailed(pluginId, _fetchFailure(e.failure));
    }

    final result = answer.result;
    // Validators are kept only while the plugin is up to date: after a
    // found update, a 304 would hide it.
    await _store.save(
      pluginId,
      checkedAt: now,
      forVersion: result is UpToDate ? plugin.version : null,
      etag: result is UpToDate
          ? answer.etag ?? (result.notModified ? etag : null)
          : null,
      lastModified: result is UpToDate
          ? answer.lastModified ?? (result.notModified ? modified : null)
          : null,
    );
    return result;
  }

  /// The user tapped Update on a plugin with an update available: reads the
  /// update source afresh and hands the package to the update path, which
  /// applies the publisher key, downgrade and permission rules. [consent] is
  /// asked whenever the update needs approval (always, for an unsigned
  /// plugin); until it accepts, the installed version keeps running.
  Future<InstallOutcome> applyUpdate(
    String pluginId, {
    required ConsentHook consent,
  }) async {
    // Task 5.20: a store build reads no update source (compiled out).
    if (golpoStoreSafe) {
      return const SourceNotAllowed(InstallSourceKind.url);
    }
    final plugin = await _updater.installer.installed.byId(pluginId);
    final source = plugin?.updateSource;
    if (plugin == null || source == null) {
      return UpdateRefused(UpdateRefusal.notInstalled, pluginId: pluginId);
    }
    final InstallSource install;
    try {
      install = await _installSource(source);
    } on RepositoryLookupException catch (e) {
      return RepositoryLookupRefused(e.failure);
    } on _SeveralPackages {
      return const PackageDownloadRefused(PackageFetchFailure.notFound);
    }
    return _updater.update(
      pluginId,
      install,
      consent: consent,
      trigger: UpdateTrigger.updateCheck,
    );
  }

  Future<InstallSource> _installSource(UpdateSource source) async {
    if (source.kind == InstallSourceKind.url) {
      // Task 5.24: a manifest link is read as a manifest and its bundle.
      return source.unpacked
          ? ManifestLinkSource(source.value, fetcher: _fetcher)
          : UrlPackageSource(source.value, fetcher: _fetcher);
    }
    final address = RepositoryAddress.tryParse(source.value);
    if (address == null) {
      throw RepositoryLookupException(
        RepositoryLookupFailure.noPackage,
        'unusable address',
      );
    }
    final release = await _resolver.latestRelease(address);
    final asset = release.onlyAsset;
    if (asset == null) throw const _SeveralPackages();
    return release.source(asset, _fetcher);
  }

  Future<_Answer> _askRepository(
    InstalledPlugin plugin,
    UpdateSource source, {
    required String? etag,
  }) async {
    final address = RepositoryAddress.tryParse(source.value);
    if (address == null) {
      return _Answer(
        CheckFailed(plugin.pluginId, UpdateCheckFailure.invalidPackage),
      );
    }
    final lookup = await _resolver.latestReleaseIfChanged(address, etag: etag);
    final release = lookup.release;
    if (release == null) {
      return _Answer(UpToDate(plugin.pluginId, notModified: true));
    }
    final asset = release.onlyAsset;
    if (asset == null) {
      return _Answer(
        CheckFailed(plugin.pluginId, UpdateCheckFailure.severalPackages),
      );
    }
    final result = await _preview(
      plugin,
      source,
      release.source(asset, _fetcher),
    );
    return _Answer(result, etag: lookup.etag);
  }

  Future<_Answer> _askLink(
    InstalledPlugin plugin,
    UpdateSource source, {
    required String? etag,
    required String? lastModified,
  }) async {
    if (source.unpacked) {
      // A manifest link has no single body to validate: the manifest and its
      // bundle are fetched afresh and the manifest's version is compared by
      // the update path (same rules as a package link, no conditional
      // request).
      final result = await _preview(
        plugin,
        source,
        ManifestLinkSource(source.value, fetcher: _fetcher),
      );
      return _Answer(result);
    }
    final fetched = await _fetcher.fetchIfChanged(
      source.value,
      etag: etag,
      lastModified: lastModified,
    );
    final bytes = fetched.bytes;
    if (bytes == null) {
      return _Answer(UpToDate(plugin.pluginId, notModified: true));
    }
    final result = await _preview(
      plugin,
      source,
      _FetchedPackage(source.value, bytes),
    );
    return _Answer(
      result,
      etag: fetched.etag,
      lastModified: fetched.lastModified,
    );
  }

  /// Runs [package] through the update path without committing it.
  Future<UpdateCheckResult> _preview(
    InstalledPlugin plugin,
    UpdateSource source,
    InstallSource package,
  ) async {
    final id = plugin.pluginId;
    final report = await _updater.preview(id, package);
    final preview = report.preview;
    if (preview != null) {
      return UpdateAvailable(
        id,
        installedVersion: preview.installedVersion,
        availableVersion: preview.offeredVersion,
        diff: preview.diff,
        fullConsent: preview.fullConsent,
        source: source,
      );
    }
    final outcome = report.outcome;
    if (outcome is UpdateRefused) {
      return switch (outcome.reason) {
        // The source offers what is installed, or something older.
        UpdateRefusal.sameVersion ||
        UpdateRefusal.downgrade ||
        UpdateRefusal.versionCollision => UpToDate(id),
        _ => CheckFailed(
          id,
          UpdateCheckFailure.refused,
          message: outcome.userMessage,
        ),
      };
    }
    if (outcome is PackageDownloadRefused) {
      return CheckFailed(id, _fetchFailure(outcome.failure));
    }
    if (outcome is InstallRefused) {
      return CheckFailed(
        id,
        UpdateCheckFailure.invalidPackage,
        message: outcome.userMessage,
      );
    }
    return CheckFailed(id, UpdateCheckFailure.invalidPackage);
  }

  bool _isRecent(DateTime last, DateTime now) {
    final elapsed = now.difference(last);
    // A clock set back is not "recent": the next check is allowed.
    return !elapsed.isNegative && elapsed < interval;
  }
}

UpdateCheckFailure _fetchFailure(PackageFetchFailure failure) =>
    switch (failure) {
      PackageFetchFailure.unavailable => UpdateCheckFailure.unavailable,
      PackageFetchFailure.notFound => UpdateCheckFailure.noPackage,
      PackageFetchFailure.insecure ||
      PackageFetchFailure.redirectNotFollowed ||
      PackageFetchFailure.privateAddress ||
      PackageFetchFailure.invalidLink ||
      PackageFetchFailure.tooLarge => UpdateCheckFailure.invalidPackage,
    };

/// What one request found, and the validators to keep if it left the plugin
/// up to date.
final class _Answer {
  const _Answer(this.result, {this.etag, this.lastModified});

  final UpdateCheckResult result;
  final String? etag;
  final String? lastModified;
}

final class _SeveralPackages implements Exception {
  const _SeveralPackages();
}

/// A package already downloaded by an update check, handed to the update
/// path as a link source (the origin is the stored link).
final class _FetchedPackage implements InstallSource {
  _FetchedPackage(String url, this._bytes)
    : origin = boundedOrigin(displayPackageUrl(url));

  final Uint8List _bytes;

  @override
  InstallSourceKind get kind => InstallSourceKind.url;

  @override
  final String origin;

  @override
  Stream<List<int>> open() => Stream.value(_bytes);
}
