/// Progress sync over the gateway (task 4.10 of add-plugin-runtime;
/// plugin-host-api spec, "Progress-sync contract").
///
/// What the spec fixes: a plugin only ever sees books acquired through it,
/// conflicts go to the latest `updatedAt`, and an offline device does not
/// call the plugin and retries when connectivity returns. What it leaves
/// open is decided here and listed on [ProgressSyncService]. The library
/// seam is the ports below; the app implements them over the library
/// database (`items.source_id` is the book's origin; the plugin-side book
/// id and a position-updated time are not stored by the library yet, which
/// is the wiring task's concern).
library;

import 'dart:async';

import 'package:golpo_core/golpo_core.dart';

import 'gateway_result.dart';
import 'plugin_gateway.dart';

/// Default wait after a `rate-limited` answer without `retryAfterSeconds`.
const Duration progressSyncDefaultBackoff = Duration(seconds: 60);

/// One library book that came from a plugin, as the sync sees it.
final class PluginOwnedBook {
  const PluginOwnedBook({
    required this.localBookId,
    required this.pluginBookId,
    required this.positionSeconds,
    required this.finished,
    required this.updatedAt,
  });

  /// The library's id of the book (never sent to the plugin).
  final String localBookId;

  /// The id the plugin knows the book by (what `search` returned).
  final String pluginBookId;

  final double positionSeconds;
  final bool finished;

  /// When the local position or finished state last changed; null when the
  /// book was never played (it is not pushed and loses to any remote entry).
  final DateTime? updatedAt;
}

/// The library books whose origin is a given plugin.
abstract interface class OwnedBooksPort {
  /// Only books acquired through [pluginId], with current local progress.
  Future<List<PluginOwnedBook>> ownedBooks(String pluginId);
}

/// Writes a winning remote position into the library.
abstract interface class LocalProgressPort {
  /// Sets the position and finished state of [localBookId] and stamps its
  /// local update time with [updatedAt] (the remote time, so the change is
  /// not pushed straight back).
  Future<void> applyRemote(
    String pluginId,
    String localBookId, {
    required double positionSeconds,
    required bool finished,
    required DateTime updatedAt,
  });
}

/// Whether the device can reach the network now.
abstract interface class SyncConnectivity {
  Future<bool> isOnline();
}

/// What the sync remembers for one plugin.
final class ProgressSyncRecord {
  const ProgressSyncRecord({
    this.pullWatermark,
    this.syncedAt = const {},
    this.retryNotBefore,
    this.deferred = false,
  });

  /// Latest remote `updatedAt` applied by a fully applied pull; the next
  /// pull asks for entries after it. Null: ask for everything.
  final DateTime? pullWatermark;

  /// Per local book id: the `updatedAt` last known to be equal on both
  /// sides (pushed and accepted, or pulled and applied). A book whose local
  /// time is later than this is pending.
  final Map<String, DateTime> syncedAt;

  /// After a rate limit: no call before this time.
  final DateTime? retryNotBefore;

  /// A sync was skipped or failed offline and is waiting for connectivity.
  final bool deferred;

  ProgressSyncRecord copyWith({
    DateTime? pullWatermark,
    Map<String, DateTime>? syncedAt,
    DateTime? retryNotBefore,
    bool clearRetry = false,
    bool? deferred,
  }) => ProgressSyncRecord(
    pullWatermark: pullWatermark ?? this.pullWatermark,
    syncedAt: syncedAt ?? this.syncedAt,
    retryNotBefore: clearRetry ? null : retryNotBefore ?? this.retryNotBefore,
    deferred: deferred ?? this.deferred,
  );
}

/// Persistence of [ProgressSyncRecord] per plugin. The design names no
/// table; the wiring task adds one (a further step of the `plugin` library
/// feature) behind this port. [InMemoryProgressSyncState] serves tests.
abstract interface class ProgressSyncState {
  Future<ProgressSyncRecord> load(String pluginId);
  Future<void> save(String pluginId, ProgressSyncRecord record);

  /// Forgets the record of [pluginId] (plugin removal, task 5.9).
  Future<void> deleteForPlugin(String pluginId);
}

final class InMemoryProgressSyncState implements ProgressSyncState {
  final _records = <String, ProgressSyncRecord>{};

  @override
  Future<ProgressSyncRecord> load(String pluginId) async =>
      _records[pluginId] ?? const ProgressSyncRecord();

  @override
  Future<void> save(String pluginId, ProgressSyncRecord record) async =>
      _records[pluginId] = record;

  @override
  Future<void> deleteForPlugin(String pluginId) async =>
      _records.remove(pluginId);
}

enum ProgressSyncOutcome {
  /// Pull and push completed.
  synced,

  /// Offline: the plugin was not called (or the network failed during the
  /// call); everything stays pending for `connectivityRestored` or the next
  /// sync.
  deferredOffline,

  /// Waiting out a `rate-limited` answer; see [ProgressSyncReport.retryAt].
  rateLimited,

  /// The plugin is missing, disabled or lacks `progress-sync`; not called.
  skipped,

  /// Another failure; see [ProgressSyncReport.error]. Pending state kept.
  failed,
}

/// What one sync did.
final class ProgressSyncReport {
  const ProgressSyncReport(
    this.outcome, {
    this.pushed = 0,
    this.pushRejected = 0,
    this.applied = 0,
    this.keptLocal = 0,
    this.ignoredForeign = 0,
    this.error,
    this.retryAt,
  });

  final ProgressSyncOutcome outcome;

  /// Entries the plugin accepted.
  final int pushed;

  /// Entries pushed in a batch the plugin did not accept in full (they stay
  /// pending).
  final int pushRejected;

  /// Remote entries written into the library.
  final int applied;

  /// Remote entries ignored because the local state is as new or newer.
  final int keptLocal;

  /// Remote entries for books that are not this plugin's, ignored.
  final int ignoredForeign;

  final GatewayError? error;
  final DateTime? retryAt;
}

/// Syncs reading positions of a plugin's own books with the plugin.
///
/// **Rules.**
/// - Own books only: [OwnedBooksPort] returns books whose origin is the
///   plugin; no other book id is sent, and pulled entries for ids not in
///   that list are ignored.
/// - Order: pull, then push, so a newer remote position is applied before
///   local state is offered.
/// - Pull: asks `since` the record's watermark. For an own book the entry
///   wins only when its `updatedAt` is strictly later than the local one
///   (a never-played book has none, so the entry wins); ties and older
///   entries leave the local state alone. The winning entry replaces
///   position and finished together. The watermark moves to the latest
///   `updatedAt` seen only after every entry was handled; a full page
///   (1000 entries) is followed by another pull, up to [maxPullRounds]
///   rounds.
/// - Push: own books played since the last agreement (`updatedAt` later
///   than the record's `syncedAt`), in batches of 1000. A batch the plugin
///   accepts in full is recorded; a smaller `accepted` records nothing (the
///   plugin does not say which were taken), so the batch is offered again
///   next sync.
/// - Offline: when [SyncConnectivity] says offline or the plugin answers
///   `network`, nothing is lost: state is untouched, the record is marked
///   deferred, and [connectivityRestored] retries every deferred plugin.
///   There is no timer or loop in here.
/// - Rate limit: the plugin is not called again until `retryAfterSeconds`
///   (default 60) has passed.
/// - Calls for one plugin are serialised: a sync started while one runs
///   returns the running one's report.
final class ProgressSyncService {
  ProgressSyncService({
    required this.gateway,
    required this.books,
    required this.local,
    required this.connectivity,
    required this.state,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Rounds of pulling when the plugin keeps returning full pages.
  static const int maxPullRounds = 20;

  final PluginGateway gateway;
  final OwnedBooksPort books;
  final LocalProgressPort local;
  final SyncConnectivity connectivity;
  final ProgressSyncState state;
  final DateTime Function() _now;

  final _running = <String, Future<ProgressSyncReport>>{};
  final _knownPlugins = <String>{};

  /// Syncs [pluginId] now (or joins the sync in flight).
  Future<ProgressSyncReport> sync(String pluginId) {
    _knownPlugins.add(pluginId);
    return _running[pluginId] ??= _sync(pluginId).whenComplete(() {
      // A block body: returning the removed future would make
      // whenComplete wait for itself.
      _running.remove(pluginId);
    });
  }

  /// Call when connectivity returns: syncs every plugin whose record is
  /// deferred (plugins this service has synced before, plus [pluginIds]).
  Future<Map<String, ProgressSyncReport>> connectivityRestored([
    Iterable<String> pluginIds = const [],
  ]) async {
    _knownPlugins.addAll(pluginIds);
    final reports = <String, ProgressSyncReport>{};
    for (final id in _knownPlugins.toList()) {
      if ((await state.load(id)).deferred) reports[id] = await sync(id);
    }
    return reports;
  }

  Future<ProgressSyncReport> _sync(String pluginId) async {
    final plugin = gateway.plugins.plugin(pluginId);
    if (plugin == null ||
        !plugin.enabled ||
        !plugin.capabilities.contains(PluginCapability.progressSync)) {
      return const ProgressSyncReport(ProgressSyncOutcome.skipped);
    }
    var record = await state.load(pluginId);
    final retry = record.retryNotBefore;
    if (retry != null && _now().isBefore(retry)) {
      return ProgressSyncReport(
        ProgressSyncOutcome.rateLimited,
        retryAt: retry,
      );
    }
    if (!await connectivity.isOnline()) {
      await state.save(pluginId, record.copyWith(deferred: true));
      return const ProgressSyncReport(ProgressSyncOutcome.deferredOffline);
    }

    var applied = 0, keptLocal = 0, foreign = 0, pushed = 0, rejected = 0;
    GatewayError? failure;

    // Pull.
    var watermark = record.pullWatermark;
    for (var round = 0; round < maxPullRounds; round++) {
      final result = await gateway.pullProgress(pluginId, watermark);
      if (result is GatewayFailure<List<PluginProgressEntry>>) {
        failure = result.error;
        break;
      }
      final entries = result.valueOrNull!;
      final owned = {
        for (final b in await books.ownedBooks(pluginId)) b.pluginBookId: b,
      };
      final synced = Map<String, DateTime>.of(record.syncedAt);
      DateTime? latest;
      for (final e in entries) {
        if (latest == null || e.updatedAt.isAfter(latest)) latest = e.updatedAt;
        final book = owned[e.bookId];
        if (book == null) {
          foreign++;
          continue;
        }
        final localTime = book.updatedAt;
        if (localTime != null && !e.updatedAt.isAfter(localTime)) {
          keptLocal++;
          continue;
        }
        final same =
            book.positionSeconds == e.positionSeconds &&
            book.finished == e.finished;
        if (!same) {
          await local.applyRemote(
            pluginId,
            book.localBookId,
            positionSeconds: e.positionSeconds,
            finished: e.finished,
            updatedAt: e.updatedAt,
          );
          applied++;
        }
        synced[book.localBookId] = e.updatedAt;
      }
      // Only now, with every entry handled, does the watermark move.
      final moved =
          latest != null && (watermark == null || latest.isAfter(watermark));
      if (moved) watermark = latest;
      record = record.copyWith(
        pullWatermark: watermark,
        syncedAt: synced,
        deferred: false,
        clearRetry: true,
      );
      await state.save(pluginId, record);
      if (entries.length < ContractLimits.maxProgressEntries || !moved) break;
    }

    // Push.
    if (failure == null) {
      final pending = [
        for (final b in await books.ownedBooks(pluginId))
          if (_isPending(b, record)) b,
      ];
      const batchSize = ContractLimits.maxProgressEntries;
      for (var i = 0; i < pending.length; i += batchSize) {
        final end = i + batchSize > pending.length
            ? pending.length
            : i + batchSize;
        final batch = pending.sublist(i, end);
        final result = await gateway.pushProgress(pluginId, [
          for (final b in batch)
            PluginProgressEntry(
              bookId: b.pluginBookId,
              positionSeconds: b.positionSeconds
                  .clamp(0.0, ContractLimits.maxDurationSeconds.toDouble())
                  .toDouble(),
              finished: b.finished,
              updatedAt: b.updatedAt!.toUtc(),
            ),
        ]);
        if (result is GatewayFailure<PluginPushResult>) {
          failure = result.error;
          break;
        }
        final accepted = result.valueOrNull!.accepted;
        pushed += accepted;
        if (accepted == batch.length) {
          final synced = Map<String, DateTime>.of(record.syncedAt);
          for (final b in batch) {
            synced[b.localBookId] = b.updatedAt!;
          }
          record = record.copyWith(syncedAt: synced);
          await state.save(pluginId, record);
        } else {
          rejected += batch.length;
        }
      }
    }

    ProgressSyncReport report(
      ProgressSyncOutcome outcome, {
      DateTime? retryAt,
    }) => ProgressSyncReport(
      outcome,
      pushed: pushed,
      pushRejected: rejected,
      applied: applied,
      keptLocal: keptLocal,
      ignoredForeign: foreign,
      error: failure,
      retryAt: retryAt,
    );

    if (failure == null) return report(ProgressSyncOutcome.synced);
    switch (failure.code) {
      case GatewayErrorCode.network:
        await state.save(pluginId, record.copyWith(deferred: true));
        return report(ProgressSyncOutcome.deferredOffline);
      case GatewayErrorCode.rateLimited:
        final seconds = failure.retryAfterSeconds;
        final at = _now().add(
          seconds == null
              ? progressSyncDefaultBackoff
              : Duration(seconds: seconds),
        );
        await state.save(pluginId, record.copyWith(retryNotBefore: at));
        return report(ProgressSyncOutcome.rateLimited, retryAt: at);
      case GatewayErrorCode.unsupported ||
          GatewayErrorCode.disabled ||
          GatewayErrorCode.notInstalled:
        return report(ProgressSyncOutcome.skipped);
      default:
        return report(ProgressSyncOutcome.failed);
    }
  }

  bool _isPending(PluginOwnedBook b, ProgressSyncRecord record) {
    final t = b.updatedAt;
    if (t == null || !isValidOpaqueId(b.pluginBookId)) return false;
    final marker = record.syncedAt[b.localBookId];
    return marker == null || t.isAfter(marker);
  }
}
