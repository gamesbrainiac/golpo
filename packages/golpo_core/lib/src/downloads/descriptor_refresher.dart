/// Descriptor refresh (add-search-and-downloads task 3.10; design D10; spec
/// "Expired and refused links").
///
/// A download's descriptor (signed URLs, headers, expiry) lives in memory
/// only. When it expires (or is within `ContractLimits.descriptorRefreshMargin`
/// of it) before a file starts, or a transfer is refused with 401, 403 or
/// 410, the manager asks the plugin again through a [DescriptorSource] and
/// the [DescriptorRefresher] decides whether the answer may be used:
///
/// * It must pass `checkDownloadDescriptor` and be structurally equal to the
///   download as enqueued ([compareRefreshedDescriptor]): same file count
///   and order, sizes, SHA-256s (present or absent alike), MIME types,
///   encryption scheme, key bytes and IVs. Only URLs, headers and the
///   expiry may change. The content key may not: the hashes describe the
///   ciphertext, so a new key for the same bytes cannot be right, and one
///   key serves the whole book (plugin contract). A refresh therefore never
///   writes the key vault; the host source calls `getDownload` without a
///   book id, which stores nothing.
/// * At most [DownloadLimits.maxDescriptorRefreshes] `getDownload` calls per
///   entry per run (in memory: the design's "per run"), whatever their
///   outcome; a call answered "offline" while the device is offline is not
///   counted and the entry waits for the network instead.
/// * One refresh per entry at a time: a second request while one runs gets
///   the same result.
///
/// * A file whose URL moves to a different registrable domain
///   ([downloadOriginDomain]) while it has partial bytes is restarted from
///   byte 0 ([filesMovedToAnotherDomain], add-librivox-debrid design D3): a
///   part file is never stitched from two servers' copies.
///
/// Nothing here holds or prints a URL, header value or key: outcomes carry
/// stable codes, and `DownloadDescriptor.toString` shows only counts.
library;

import 'dart:async';

import '../../library/db/tables.dart' show DownloadFileState;
import '../../playback/clock.dart';
import '../plugins/contracts/contract_equality.dart';
import '../plugins/contracts/contract_limits.dart';
import '../plugins/contracts/download_descriptor.dart';
import '../plugins/public_suffix.dart';
import '../search/cancel_token.dart';
import 'download_limits.dart';
import 'download_models.dart';
import 'plugin_settings_fix.dart';

/// The domain a download file's bytes come from, for the restart-from-zero
/// rule of add-librivox-debrid design D3: the registrable domain (eTLD+1,
/// from the pinned Public Suffix List snapshot) of [url]'s host, or, when
/// the host has none (an IP address, `localhost`, a public suffix itself),
/// the host itself in lower case. `ia800.us.archive.org` and `archive.org`
/// share `archive.org`; `archive.org` and `energycdn.com` do not.
String downloadOriginDomain(Uri url) =>
    registrableDomain(url.host) ?? url.host.toLowerCase();

/// The ordinals of [stored]'s files that an accepted [fresh] descriptor
/// moves to a different [downloadOriginDomain] than [current] (where their
/// partial bytes and validators came from) while they still need bytes
/// (pending or transferring). Those files restart from byte 0. Files whose
/// bytes are all in (downloaded, verifying, decrypting, complete) or that
/// failed are never listed. [fresh] must already have passed
/// [compareRefreshedDescriptor].
Set<int> filesMovedToAnotherDomain(
  DownloadRecord stored,
  DownloadDescriptor current,
  DownloadDescriptor fresh,
) => {
  for (final f in stored.files)
    if ((f.state == DownloadFileState.pending ||
            f.state == DownloadFileState.transferring) &&
        f.ordinal < current.files.length &&
        f.ordinal < fresh.files.length &&
        downloadOriginDomain(current.files[f.ordinal].url) !=
            downloadOriginDomain(fresh.files[f.ordinal].url))
      f.ordinal,
};

/// Why the plugin gave no descriptor.
enum DescriptorFetchError {
  /// The plugin's account needs signing in (`auth-required`).
  authRequired,

  /// The account does not own the title any more (`not-entitled`).
  notEntitled,

  /// The device has no network (the host's `offline`).
  offline,

  /// Plugin timeout, crash, rate limit, the plugin's own network error or
  /// another failure worth trying again.
  transient,

  /// The plugin cannot be called (disabled, suspended, removed, damaged,
  /// unsupported): trying again does not help.
  refused,
}

/// What a [DescriptorSource] answered.
sealed class DescriptorFetch {
  const DescriptorFetch();
}

/// A validated descriptor.
final class DescriptorFetched extends DescriptorFetch {
  const DescriptorFetched(this.descriptor);

  final DownloadDescriptor descriptor;

  @override
  String toString() => 'DescriptorFetched($descriptor)';
}

/// No descriptor, for [error].
final class DescriptorFetchFailed extends DescriptorFetch {
  const DescriptorFetchFailed(
    this.error, {
    this.pluginHasAccount = true,
    this.pluginNetworkError = false,
  });

  final DescriptorFetchError error;

  /// Whether the plugin declares the `account` capability. False selects the
  /// "Plugin settings" fixes ([PluginSettingsFailure]); the default keeps
  /// the sign-in handling.
  final bool pluginHasAccount;

  /// The failure was the plugin's own `network` error ([error] is then
  /// [DescriptorFetchError.transient] or [DescriptorFetchError.offline]).
  final bool pluginNetworkError;

  @override
  String toString() => 'DescriptorFetchFailed(${error.name})';
}

/// Asks the plugin of an entry for a fresh descriptor of its title. The
/// host's implementation is `GatewayDescriptorSource` over
/// `PluginGateway.getDownload` (golpo_plugin_host).
abstract interface class DescriptorSource {
  /// The descriptor of `entry.itemId` at `entry.pluginId`. Must store no
  /// content key. Should not throw; a thrown error counts as
  /// [DescriptorFetchError.transient]. [cancel] is cancelled when the
  /// manager no longer wants the answer.
  Future<DescriptorFetch> fetch(DownloadEntry entry, CancelToken cancel);
}

/// Why a refreshed descriptor is not the download that was enqueued.
enum RefreshMismatch {
  fileCount,
  size,
  checksum,
  mimeType,
  encryption,
  key,
  iv,
}

/// The first way [fresh] differs structurally from the download as stored
/// ([stored]: sizes, hashes, MIME types, scheme) and as held in memory
/// ([current]: key and IVs), or null when it may replace [current].
RefreshMismatch? compareRefreshedDescriptor(
  DownloadRecord stored,
  DownloadDescriptor current,
  DownloadDescriptor fresh,
) {
  final files = stored.files;
  if (fresh.files.length != files.length ||
      fresh.files.length != current.files.length) {
    return RefreshMismatch.fileCount;
  }
  for (var i = 0; i < files.length; i++) {
    final was = files[i];
    final now = fresh.files[i];
    if (was.ordinal != i) return RefreshMismatch.fileCount;
    if (now.sizeBytes != was.sizeBytes ||
        now.sizeBytes != current.files[i].sizeBytes) {
      return RefreshMismatch.size;
    }
    if (now.sha256 != was.sha256) return RefreshMismatch.checksum;
    if (now.mimeType != was.mimeType) return RefreshMismatch.mimeType;
  }
  final key = current.contentKey;
  final freshKey = fresh.contentKey;
  if (freshKey?.scheme.wireName != stored.entry.encryptionScheme ||
      freshKey?.scheme != key?.scheme) {
    return RefreshMismatch.encryption;
  }
  if (key == null || freshKey == null) return null;
  if (!bytesEqual(key.key, freshKey.key)) return RefreshMismatch.key;
  if (key.perFile != freshKey.perFile || !bytesEqual(key.iv, freshKey.iv)) {
    return RefreshMismatch.iv;
  }
  for (var i = 0; i < files.length; i++) {
    if (!bytesEqual(current.files[i].iv, fresh.files[i].iv)) {
      return RefreshMismatch.iv;
    }
  }
  return null;
}

/// Why a refresh leaves the entry needing attention: the stable
/// `state_reason` [code], the fix offered ([fix]) and the user's text.
enum RefreshAttention {
  /// The plugin's descriptor no longer describes the enqueued files.
  changed('descriptor-changed', 'retry', 'The store changed this download'),

  /// The plugin's account must sign in again ("Sign in").
  signIn('auth-required', 'sign-in', 'Sign in to continue this download'),

  /// The account does not own the title; never retried on its own.
  notEntitled('not-entitled', 'retry', 'Not available on this account'),

  /// The refreshed descriptor broke a download limit.
  invalid(
    DownloadLimits.rejectionCode,
    'retry',
    'The store changed this download',
  ),

  /// `getDownload` kept failing or the plugin cannot be called.
  failed('refresh-failed', 'retry', 'Could not renew the download link'),

  /// A plugin without an account: its `getDownload` says `auth-required`
  /// (its key or route needs fixing in its settings).
  settingsAuth(
    'plugin-settings-auth-required',
    PluginSettingsAttentionFix.settingsOnly,
    PluginSettingsFixStrings.checkSettings,
  ),

  /// A plugin without an account: `not-entitled`. The sentence needs the
  /// plugin's name; this is the nameless form, see
  /// [PluginSettingsFixStrings.couldNotPrepare].
  settingsNotEntitled(
    'plugin-settings-not-entitled',
    PluginSettingsAttentionFix.retryAndSettings,
    'This plugin could not prepare this download. Its activity log says why.',
  ),

  /// A plugin without an account: its own `network` error kept happening.
  settingsNetwork(
    'plugin-settings-network',
    PluginSettingsAttentionFix.retryAndSettings,
    PluginSettingsFixStrings.networkAttention,
  ),

  /// The entry used up [DownloadLimits.maxDescriptorRefreshes] this run.
  limit('refresh-limit', 'retry', 'Could not renew the download link');

  const RefreshAttention(this.code, this.fix, this.userMessage);

  final String code;
  final String fix;
  final String userMessage;
}

/// What an entry needs when its plugin gave no descriptor because of the
/// account ([DescriptorFetchFailed.error]); null for every other failure.
RefreshAttention? accountAttentionOf(DescriptorFetchFailed failure) =>
    switch (failure.error) {
      DescriptorFetchError.authRequired =>
        failure.pluginHasAccount
            ? RefreshAttention.signIn
            : RefreshAttention.settingsAuth,
      DescriptorFetchError.notEntitled =>
        failure.pluginHasAccount
            ? RefreshAttention.notEntitled
            : RefreshAttention.settingsNotEntitled,
      DescriptorFetchError.offline ||
      DescriptorFetchError.transient ||
      DescriptorFetchError.refused => null,
    };

/// The result of [DescriptorRefresher.refresh].
sealed class RefreshOutcome {
  const RefreshOutcome();
}

/// Use [descriptor] from now on: the fresh files (URLs, headers) and expiry
/// with the enqueued chapters and content key. The files of
/// [restartFromZero] moved to another domain ([filesMovedToAnotherDomain]):
/// the manager discards their partial bytes and validators first.
final class RefreshAccepted extends RefreshOutcome {
  const RefreshAccepted(this.descriptor, {this.restartFromZero = const {}});

  final DownloadDescriptor descriptor;
  final Set<int> restartFromZero;

  @override
  String toString() => 'RefreshAccepted($descriptor)';
}

/// The entry needs attention for [attention]; [mismatch] says how a
/// refused descriptor differed.
final class RefreshNeedsAttention extends RefreshOutcome {
  const RefreshNeedsAttention(this.attention, {this.mismatch});

  final RefreshAttention attention;
  final RefreshMismatch? mismatch;

  @override
  String toString() =>
      'RefreshNeedsAttention(${attention.code}'
      '${mismatch == null ? '' : ', ${mismatch!.name}'})';
}

/// The device is offline: the entry waits for the network (not counted).
final class RefreshWaitOffline extends RefreshOutcome {
  const RefreshWaitOffline();

  @override
  String toString() => 'RefreshWaitOffline()';
}

/// The refresh was abandoned (pause, cancel, policy hold, dispose); the
/// answer, if any, is dropped.
final class RefreshDropped extends RefreshOutcome {
  const RefreshDropped();

  @override
  String toString() => 'RefreshDropped()';
}

/// Where a file stood when a refresh was accepted.
typedef RefreshMark = ({int ordinal, int bytes});

final class _EntryRefresh {
  int count = 0;
  bool stale = false;
  DateTime? acceptedAt;
  RefreshMark? acceptedMark;
  Future<RefreshOutcome>? inflight;
  CancelToken? cancel;
}

/// Refreshes descriptors for the download manager (see the library doc).
final class DescriptorRefresher {
  DescriptorRefresher(this._source, {required this._clock});

  final DescriptorSource _source;
  final Clock _clock;
  final Map<String, _EntryRefresh> _entries = {};

  _EntryRefresh _entry(String entryId) =>
      _entries.putIfAbsent(entryId, _EntryRefresh.new);

  /// `getDownload` calls made for [entryId] this run.
  int refreshCount(String entryId) => _entries[entryId]?.count ?? 0;

  /// Whether a refresh of [entryId] is running.
  bool isRefreshing(String entryId) => _entries[entryId]?.inflight != null;

  /// Whether [entryId] must refresh [current] before a file starts at
  /// [now]: its link was refused ([markStale]), or it expires within the
  /// margin. A descriptor accepted less than the margin ago is used even if
  /// it claims to expire sooner (a refused link then refreshes it), so a
  /// plugin that hands out short links cannot loop the entry.
  bool isDue(String entryId, DownloadDescriptor current, DateTime now) {
    final state = _entries[entryId];
    if (state != null && state.stale) return true;
    if (!current.needsRefresh(now)) return false;
    final accepted = state?.acceptedAt;
    return accepted == null ||
        now.difference(accepted) >= ContractLimits.descriptorRefreshMargin;
  }

  /// A transfer of [entryId] was refused with 401, 403 or 410: the next
  /// start refreshes first, expiry or not.
  void markStale(String entryId) => _entry(entryId).stale = true;

  /// The first unfinished file and its bytes when the last refresh of
  /// [entryId] was accepted, or null if none was this run. A refusal of
  /// that file with no bytes since means the fresh link failed too.
  RefreshMark? acceptedMark(String entryId) => _entries[entryId]?.acceptedMark;

  /// Refreshes [current] of [record]'s entry. While a refresh of the entry
  /// runs, returns that one's result. [offline] tells whether the device is
  /// offline now (null: never treated as offline, so an `offline` answer is
  /// retried like a transient failure).
  Future<RefreshOutcome> refresh(
    DownloadRecord record,
    DownloadDescriptor current, {
    bool Function()? offline,
  }) {
    final state = _entry(record.entry.id);
    final running = state.inflight;
    if (running != null) return running;
    final cancel = CancelToken();
    state.cancel = cancel;
    late final Future<RefreshOutcome> result;
    result = _run(record, current, state, cancel, offline).whenComplete(() {
      if (identical(state.inflight, result)) {
        state
          ..inflight = null
          ..cancel = null;
      }
    });
    state.inflight = result;
    return result;
  }

  Future<RefreshOutcome> _run(
    DownloadRecord record,
    DownloadDescriptor current,
    _EntryRefresh state,
    CancelToken cancel,
    bool Function()? offline,
  ) async {
    // Yield first, so the caller has registered the work before anything
    // can complete.
    await Future<void>.value();
    while (true) {
      if (cancel.isCancelled) return const RefreshDropped();
      if (state.count >= DownloadLimits.maxDescriptorRefreshes) {
        return const RefreshNeedsAttention(RefreshAttention.limit);
      }
      state.count++;
      DescriptorFetch fetch;
      try {
        fetch = await _source.fetch(record.entry, cancel);
      } on Object {
        // Never rethrown or kept: its text could name anything.
        fetch = const DescriptorFetchFailed(DescriptorFetchError.transient);
      }
      if (cancel.isCancelled) return const RefreshDropped();
      switch (fetch) {
        case DescriptorFetched(:final descriptor):
          if (checkDownloadDescriptor(descriptor, kind: record.entry.kind) !=
              null) {
            return const RefreshNeedsAttention(RefreshAttention.invalid);
          }
          final mismatch = compareRefreshedDescriptor(
            record,
            current,
            descriptor,
          );
          if (mismatch != null) {
            return RefreshNeedsAttention(
              RefreshAttention.changed,
              mismatch: mismatch,
            );
          }
          final restart = filesMovedToAnotherDomain(
            record,
            current,
            descriptor,
          );
          final next = record.files
              .where((f) => f.state != DownloadFileState.complete)
              .firstOrNull;
          state
            ..stale = false
            ..acceptedAt = _clock.now()
            ..acceptedMark = next == null
                ? null
                // A file restarted from 0 has no bytes at acceptance.
                : (
                    ordinal: next.ordinal,
                    bytes: restart.contains(next.ordinal) ? 0 : next.bytesDone,
                  );
          return RefreshAccepted(
            DownloadDescriptor(
              files: descriptor.files,
              chapters: current.chapters,
              contentKey: current.contentKey,
              expiresAt: descriptor.expiresAt,
            ),
            restartFromZero: restart,
          );
        case DescriptorFetchFailed(
          :final error,
          :final pluginHasAccount,
          :final pluginNetworkError,
        ):
          final account = accountAttentionOf(fetch);
          if (account != null) return RefreshNeedsAttention(account);
          switch (error) {
            case DescriptorFetchError.authRequired ||
                DescriptorFetchError.notEntitled ||
                DescriptorFetchError.refused:
              return const RefreshNeedsAttention(RefreshAttention.failed);
            case DescriptorFetchError.offline when offline != null && offline():
              state.count--;
              return const RefreshWaitOffline();
            case DescriptorFetchError.offline || DescriptorFetchError.transient:
              if (state.count >= DownloadLimits.maxDescriptorRefreshes) {
                return RefreshNeedsAttention(
                  !pluginHasAccount && pluginNetworkError
                      ? RefreshAttention.settingsNetwork
                      : RefreshAttention.failed,
                );
              }
              await _wait(DownloadLimits.descriptorRefreshRetryDelay, cancel);
          }
      }
    }
  }

  Future<void> _wait(Duration delay, CancelToken cancel) {
    final done = Completer<void>();
    final timer = _clock.schedule(delay, () {
      if (!done.isCompleted) done.complete();
    });
    cancel.onCancel(() {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    });
    return done.future;
  }

  /// Stops the refresh of [entryId], if one runs; its result is
  /// [RefreshDropped]. The count and marks stay.
  void abandon(String entryId) {
    final state = _entries[entryId];
    if (state == null) return;
    state.cancel?.cancel();
    state
      ..inflight = null
      ..cancel = null;
  }

  /// A new run of [entryId] (the user retried, or signed in): the count
  /// starts again. A refused link stays refused.
  void reset(String entryId) {
    final state = _entries[entryId];
    if (state == null) return;
    state
      ..count = 0
      ..acceptedAt = null
      ..acceptedMark = null;
  }

  /// [entryId] is finished or cancelled: forgets everything of it.
  void forget(String entryId) {
    abandon(entryId);
    _entries.remove(entryId);
  }
}
