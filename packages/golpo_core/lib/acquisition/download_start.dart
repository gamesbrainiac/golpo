/// From a completed acquisition to a queued download (task SRD-214;
/// book-acquisition spec "Automatic download after acquisition"; design D6,
/// D8 and D14).
///
/// The [AcquisitionEnqueuer] runs after a title is the user's (a verified
/// credit spend, a free title, an owned title, a verified pending
/// acquisition). It asks the plugin for the download descriptor, checks it
/// with `checkDownloadDescriptor` BEFORE anything is stored, enqueues it in
/// the download manager and forgets the pending acquisition.
///
/// * **Never respends.** The enqueuer has no `AcquirePort`: nothing in this
///   file can reach `acquire`. A failure after the acquisition (the
///   descriptor call, the enqueue, the key store) ends in
///   [DownloadWillRetry]; "Download now" calls [AcquisitionEnqueuer.start]
///   again, which only repeats the download step.
/// * **Idempotent.** A second tap while a start runs joins it; after a
///   success the recorded [DownloadStarted] is returned without another
///   plugin call; a retry after a crash finds the open entry of the title in
///   the manager (it merges, it never queues twice).
/// * **Rejected descriptors** ([DownloadDescriptorRejected]) store nothing:
///   no entry, no key. The acquisition and its audit row stay as they are.
/// * **Hand-off data.** The entry's `metadataJson` carries the source link
///   `golpo://plugin/<pluginId>/book/<itemId>` ([pluginBookSourceUrl]) as
///   `sourceUrl`; the `audiobook` hand-off handler (task 3.14) records it
///   with the book. It also carries the optional `playback` object
///   ([downloadPlaybackFromDescriptor]: chapters and, for one file, its
///   length) that `DownloadBookSource` shows while the book plays from its
///   staged files.
/// * **Preparing** (add-librivox-debrid task 2.2; downloads spec "Waiting
///   while a source prepares a download"). When the first `getDownload`
///   fails with `rate-limited` and a `retryAfterSeconds`, the step reports
///   [DownloadPreparing] through [DownloadStarter.statusOf] and
///   [DownloadStarter.changes] and calls again after that many seconds,
///   clamped to [DownloadLimits.downloadPrepareMinWait] ..
///   [DownloadLimits.downloadPrepareMaxWait], on the injected [Clock]. It
///   ends at a descriptor (queued as usual), another failure (today's
///   outcomes), [DownloadStarter.cancelPreparing]
///   ([DownloadPrepareCancelled]) or [DownloadLimits.downloadPrepareCap]
///   after the first call ([DownloadPrepareTooLong]). Nothing about it is
///   stored: a restart forgets it, and nothing asks again until the user
///   starts the step. A rate limit without a retry time stays
///   [DownloadWillRetry] as before.
library;

import 'dart:async';
import 'dart:convert';

import '../library/db/tables.dart' show DownloadKind;
import '../playback/clock.dart';
import '../src/downloads/downloads.dart';
import '../src/plugins/contracts/download_descriptor.dart';
import '../src/search/cancel_token.dart';
import '../src/search/library_duplicate.dart' show pluginBookSourceUrl;
import 'acquisition_ports.dart';
import 'preparing_detail.dart';
import 'preparing_entries.dart';

/// The words of the download step.
abstract final class DownloadStartStrings {
  /// After the entry was queued.
  static const added = 'Added to downloads';

  /// The acquisition worked, the download step did not.
  static const willRetry = 'This book is available. Download will retry.';

  /// The action beside [willRetry].
  static const downloadNow = 'Download now';

  /// The plugin's descriptor was refused by the host's checks.
  static const rejected = 'This download is not valid and was not added.';

  /// While the source prepares the download ([DownloadPreparing]).
  static const preparing = 'Preparing download';

  /// After [DownloadLimits.downloadPrepareCap] ([DownloadPrepareTooLong]).
  static const takingLonger = 'This is taking longer than usual';
}

/// What a start of the download step came to.
sealed class DownloadStartOutcome {
  const DownloadStartOutcome();
}

/// The title is in the download queue (just now, or it already was).
final class DownloadStarted extends DownloadStartOutcome {
  const DownloadStarted({required this.entryId, required this.alreadyQueued});

  final String entryId;

  /// The manager merged the request into an entry that was already open.
  final bool alreadyQueued;
}

/// The title is owned but the download could not be queued now (network,
/// the plugin, the store, secure storage). Nothing was spent again; the
/// action tries just this step again.
final class DownloadWillRetry extends DownloadStartOutcome {
  const DownloadWillRetry(this.code, {this.reason});

  /// A taxonomy word (`network`, `auth-required`, `storage`, ...).
  final String code;
  final String? reason;
}

/// The descriptor was refused: nothing was queued or stored. The acquisition
/// stays as it was.
final class DownloadDescriptorRejected extends DownloadStartOutcome {
  const DownloadDescriptorRejected(this.code, this.message);

  /// `invalid-descriptor`, `unsupported-cipher`, ...
  final String code;

  /// Plain host text for the user (never plugin text).
  final String message;
}

/// The source is preparing the download: `getDownload` answered
/// `rate-limited` with a retry time and will be called again at
/// [nextCallAt]. Not final: [DownloadStarter.statusOf] reports it while
/// [DownloadStarter.start] has not completed. Nothing is queued yet.
final class DownloadPreparing extends DownloadStartOutcome {
  const DownloadPreparing({
    required this.since,
    required this.nextCallAt,
    this.preparing,
    this.figureSince,
  });

  /// When the first `getDownload` call of this start was made.
  final DateTime since;

  /// When the next call is due (or, for the last wait, when the step gives
  /// up with [DownloadPrepareTooLong]).
  final DateTime nextCallAt;

  /// What the host kept of the last answer's `preparing` detail (host API
  /// 1.2, design D15): already validated by the gateway, null when the
  /// answer had none or nothing passed. Only for fixed host sentences.
  final PreparingDetail? preparing;

  /// Since when the percent of [preparing] is the same
  /// ([preparingFigureSince]); null when it shows none.
  final DateTime? figureSince;
}

/// The source was still preparing [DownloadLimits.downloadPrepareCap] after
/// the first call. Nothing was queued; the screen offers "Try again" (a new
/// [DownloadStarter.start], with a fresh cap) and "Plugin settings". Never a
/// direct download (owner decision 2026-12-23).
final class DownloadPrepareTooLong extends DownloadStartOutcome {
  const DownloadPrepareTooLong();
}

/// The user cancelled while preparing ([DownloadStarter.cancelPreparing]).
/// Nothing was queued and [DownloadStarter.statusOf] is null again, so the
/// screen offers the Download action again.
final class DownloadPrepareCancelled extends DownloadStartOutcome {
  const DownloadPrepareCancelled();
}

/// A plugin WITHOUT the `account` capability failed `getDownload` with
/// `auth-required`, `not-entitled` or `network` (add-librivox-debrid task
/// 2.3). Nothing was queued. The screen shows [PluginSettingsFailure.message]
/// and a button per [PluginSettingsFailure.fixes]: "Try again" calls
/// [DownloadStarter.start] again, "Plugin settings" opens the plugin's detail
/// screen. Plugins with an account never get this outcome.
final class DownloadNeedsPluginSettings extends DownloadStartOutcome {
  const DownloadNeedsPluginSettings(this.failure, {this.reason});

  final PluginSettingsFailure failure;
  final String? reason;

  /// The taxonomy word of the failure.
  String get code => failure.code;

  /// The buttons, in order.
  List<PluginSettingsFix> get fixes => failure.fixes;

  /// The host sentence for [pluginName]; never plugin text.
  String message(String pluginName) => failure.message(pluginName);
}

/// What the descriptor call said.
sealed class StartDescriptorResult {
  const StartDescriptorResult();
}

/// The plugin returned a descriptor the host's contract check accepted.
/// Nothing was stored: no content key either.
final class StartDescriptorFetched extends StartDescriptorResult {
  const StartDescriptorFetched(this.descriptor);

  final DownloadDescriptor descriptor;
}

/// The call failed. [code] and [reason] are the plugin error taxonomy; see
/// [isDescriptorRejection].
final class StartDescriptorFailed extends StartDescriptorResult {
  const StartDescriptorFailed(
    this.code, {
    this.reason,
    this.retryAfterSeconds,
    this.pluginHasAccount = true,
    this.preparing,
  });

  final String code;

  /// Whether the plugin declares the `account` capability. False selects the
  /// "Plugin settings" outcomes ([DownloadNeedsPluginSettings]); the default
  /// keeps today's.
  final bool pluginHasAccount;
  final String? reason;

  /// The plugin's retry time of a `rate-limited` failure, when it gave one.
  final int? retryAfterSeconds;

  /// The validated `preparing` detail of a `getDownload` failure with code
  /// `rate-limited` and a [retryAfterSeconds] (host API 1.2, design D15).
  /// The gateway sets it only there and only with what passed its rules;
  /// null for every other failure and for plugins below API 1.2.
  final PreparingDetail? preparing;
}

/// The wait before the next `getDownload` call of a preparing download, or
/// null when [result] does not start (or continue) preparing: only a
/// `rate-limited` failure with a retry time does. The retry time is clamped
/// to [DownloadLimits.downloadPrepareMinWait] ..
/// [DownloadLimits.downloadPrepareMaxWait].
Duration? downloadPrepareWait(StartDescriptorResult result) {
  if (result is! StartDescriptorFailed || result.code != 'rate-limited') {
    return null;
  }
  final seconds = result.retryAfterSeconds;
  if (seconds == null) return null;
  return Duration(
    seconds: seconds.clamp(
      DownloadLimits.downloadPrepareMinWait.inSeconds,
      DownloadLimits.downloadPrepareMaxWait.inSeconds,
    ),
  );
}

/// Whether a `getDownload` failure means the plugin answered with a
/// descriptor the contract refused (a `plugin-fault` with reason
/// `invalid-descriptor` or `unsupported-cipher`), as opposed to a failure
/// that a retry could cure.
bool isDescriptorRejection(String code, String? reason) =>
    code == 'plugin-fault' &&
    (reason == 'invalid-descriptor' || reason == 'unsupported-cipher');

/// Fetches the download descriptor of an owned title (`getDownload`). The
/// adapter must NOT store the content key: the enqueuer does that through
/// [DownloadKeyWriter] once the entry (and so its book id) exists.
abstract interface class DownloadDescriptorPort {
  /// Must not throw; anything thrown counts as a retryable failure.
  Future<StartDescriptorResult> fetch(PluginTitle title, CancelToken cancel);
}

/// Stores the content key of an accepted, queued descriptor under the
/// entry's `bookId`. Optional: without one, the descriptor port's adapter is
/// responsible for the key.
abstract interface class DownloadKeyWriter {
  /// Completes when the key (if the descriptor has one) is stored. Throws
  /// when it could not be stored; saving again replaces the book's key.
  Future<void> save(
    String bookId,
    PluginTitle title,
    DownloadDescriptor descriptor,
  );
}

/// The part of the download manager the enqueuer uses.
abstract interface class DownloadEnqueueSink {
  Future<EnqueueOutcome> enqueue(DownloadRequest request);
}

/// [DownloadEnqueueSink] over the real [DownloadManager].
final class DownloadManagerSink implements DownloadEnqueueSink {
  const DownloadManagerSink(this._manager);

  final DownloadManager _manager;

  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) =>
      _manager.enqueue(request);
}

/// What the acquisition controller and the pending service call.
abstract interface class DownloadStarter {
  /// Starts (or repeats) the download step of an owned [title]. Never
  /// spends. Never throws.
  Future<DownloadStartOutcome> start(
    PluginTitle title, {
    required String bookTitle,
    List<String> authors = const [],
    Uri? coverUrl,
  });

  /// Forgets the last outcome of [title]: its entry is gone (cancelled or
  /// removed) or finished, so the screen must not keep saying "Added to
  /// downloads". Does nothing while a start of the title runs.
  void forget(PluginTitle title);

  /// The last outcome for [title], or null when none was started (or the
  /// last start was cancelled while preparing). [DownloadPreparing] while a
  /// start waits for the source.
  DownloadStartOutcome? statusOf(PluginTitle title);

  /// Stops a start of [title] that is preparing ([DownloadPreparing]): no
  /// further `getDownload` call is made, a call in flight is cancelled and
  /// its answer ignored, and the start completes with
  /// [DownloadPrepareCancelled]. Returns false (and does nothing) when the
  /// title is not preparing.
  bool cancelPreparing(PluginTitle title);

  /// Fires with the title whose [statusOf] changed.
  Stream<PluginTitle> get changes;

  /// Resumes every download that the queue still keeps as preparing (call
  /// once at app start): each asks `getDownload` once at once. Never throws.
  Future<void> resumePreparing();
}

/// The one implementation of [DownloadStarter].
final class AcquisitionEnqueuer implements DownloadStarter {
  AcquisitionEnqueuer({
    required this._descriptors,
    required this._manager,
    this._keys,
    this._onEnqueued,
    this._clock = const SystemClock(),
    this._preparing,
    this._connectivity,
    this._onlineChanges,
    this._pluginNameOf,
  }) {
    _storeChanges = _preparing?.changes.listen((_) => _requestSync());
  }

  final DownloadDescriptorPort _descriptors;
  final DownloadEnqueueSink _manager;
  final DownloadKeyWriter? _keys;

  /// Times the waits of a preparing download and its cap.
  final Clock _clock;

  /// Called once per title when its entry is queued: the wiring passes
  /// `PendingAcquisitions.forget`. Never called on a failure, so the pending
  /// record survives until the download step worked.
  final void Function(PluginTitle title)? _onEnqueued;

  /// The preparing entries of the download queue; null keeps the wait in
  /// memory only.
  final PreparingEntries? _preparing;

  /// Whether the device is online; calls of a preparing download are
  /// skipped while it is not. Null means always online.
  final ConnectivityPort? _connectivity;

  /// Fires when the network changes (true: online), so a preparing
  /// download that waited for it asks at once.
  final Stream<bool>? _onlineChanges;

  /// The display name of a plugin, for a resumed download's book screen.
  final Future<String?> Function(String pluginId)? _pluginNameOf;

  StreamSubscription<void>? _storeChanges;
  bool _disposed = false;
  bool _syncing = false;
  bool _syncAgain = false;
  final _polls = <String, _Poll>{};

  final _status = <String, DownloadStartOutcome>{};

  /// The titles whose last outcome is [DownloadPrepareTooLong].
  final _stoppedTitles = <String, PluginTitle>{};
  final _running = <String, Future<DownloadStartOutcome>>{};
  final _waits = <String, _PrepareWait>{};
  final _changes = StreamController<PluginTitle>.broadcast();

  static String _key(PluginTitle t) => '${t.pluginId}\u0000${t.sourceId}';

  @override
  Stream<PluginTitle> get changes => _changes.stream;

  @override
  DownloadStartOutcome? statusOf(PluginTitle title) => _status[_key(title)];

  @override
  bool cancelPreparing(PluginTitle title) {
    final key = _key(title);
    for (final poll in _polls.values.toList()) {
      if (poll.titleKey != key || poll.wait.cancelled) continue;
      poll.wait.cancel();
      final store = _preparing;
      if (store != null) {
        unawaited(
          store.remove(poll.entryId).then<void>((_) {}, onError: (Object _) {}),
        );
      }
      return true;
    }
    final wait = _waits[key];
    if (wait == null || wait.cancelled) return false;
    wait.cancel();
    return true;
  }

  @override
  void forget(PluginTitle title) {
    final key = _key(title);
    if (_running.containsKey(key)) return;
    _status.remove(key);
  }

  @override
  Future<DownloadStartOutcome> start(
    PluginTitle title, {
    required String bookTitle,
    List<String> authors = const [],
    Uri? coverUrl,
  }) {
    final key = _key(title);
    // A title that was started before is NOT answered from memory: its entry
    // may be gone (cancelled, removed), and "Added to downloads" must only
    // follow a stored entry. The manager merges a repeat into an open entry,
    // so asking again is safe (tablet run of 2026-12-23).
    return _running[key] ??= _run(title, bookTitle, authors, coverUrl)
        .whenComplete(() {
          _running.remove(key);
        });
  }

  /// Starts the step again for every title whose last outcome was
  /// [DownloadWillRetry] (for example when the network returns). Titles that
  /// need a title text use [bookTitles].
  Future<void> retryAll(Map<PluginTitle, String> bookTitles) async {
    for (final entry in bookTitles.entries) {
      final last = _status[_key(entry.key)];
      if (last is DownloadWillRetry ||
          (last is DownloadNeedsPluginSettings && last.code == 'network')) {
        await start(entry.key, bookTitle: entry.value);
      }
    }
  }

  Future<DownloadStartOutcome> _run(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    Uri? coverUrl,
  ) async {
    final outcome = await _attempt(title, bookTitle, authors, coverUrl);
    final key = _key(title);
    if (outcome is DownloadPrepareCancelled) {
      // Forgotten, so the screen offers Download again.
      _status.remove(key);
    } else {
      _status[key] = outcome;
      if (outcome is DownloadPrepareTooLong) _stoppedTitles[key] = title;
    }
    _changed(title);
    return outcome;
  }

  void _changed(PluginTitle title) {
    if (!_changes.isClosed) _changes.add(title);
  }

  Future<StartDescriptorResult> _fetch(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    try {
      return await _descriptors.fetch(title, cancel);
    } on Object {
      return const StartDescriptorFailed('exception');
    }
  }

  /// The descriptor call, repeated while the source prepares (see the
  /// library doc), then [_enqueue].
  Future<DownloadStartOutcome> _attempt(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    Uri? coverUrl,
  ) {
    final store = _preparing;
    if (store != null) {
      return _attemptStored(store, title, bookTitle, authors, coverUrl);
    }
    return _attemptInMemory(title, bookTitle, authors, coverUrl);
  }

  /// The task 2.2 wait: nothing is stored.
  Future<DownloadStartOutcome> _attemptInMemory(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    Uri? coverUrl,
  ) async {
    final key = _key(title);
    final since = _clock.now();
    final deadline = since.add(DownloadLimits.downloadPrepareCap);
    _PrepareWait? wait;
    PreparingDetail? shown;
    DateTime? figureSince;
    try {
      while (true) {
        final cancel = CancelToken();
        wait?.call = cancel;
        final fetched = await _fetch(title, cancel);
        // A call that was in flight at Cancel: its answer is ignored.
        if (wait != null && wait.cancelled) {
          return const DownloadPrepareCancelled();
        }
        final delay = downloadPrepareWait(fetched);
        if (delay == null) {
          return await _enqueue(title, bookTitle, authors, fetched, coverUrl);
        }
        final now = _clock.now();
        if (!now.isBefore(deadline)) return const DownloadPrepareTooLong();
        var next = now.add(delay);
        // No call at or after the cap: the last wait ends at the cap.
        final last = !next.isBefore(deadline);
        if (last) next = deadline;
        wait ??= _waits[key] = _PrepareWait();
        final detail = fetched is StartDescriptorFailed
            ? fetched.preparing
            : null;
        figureSince = preparingFigureSince(
          detail,
          at: now,
          before: shown,
          since: figureSince,
        );
        shown = detail;
        _status[key] = DownloadPreparing(
          since: since,
          nextCallAt: next,
          preparing: detail,
          figureSince: figureSince,
        );
        _changed(title);
        if (!await wait.sleep(_clock, next.difference(now))) {
          return const DownloadPrepareCancelled();
        }
        if (last) return const DownloadPrepareTooLong();
      }
    } finally {
      if (wait != null) {
        wait.cancel();
        if (identical(_waits[key], wait)) _waits.remove(key);
      }
    }
  }

  // ------------------------------------------------- preparing entries

  /// The download step with a stored preparing entry (design D15).
  Future<DownloadStartOutcome> _attemptStored(
    PreparingEntries store,
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    Uri? coverUrl,
  ) async {
    final author = authors.isEmpty ? null : authors.join(', ');
    PreparingEntry? open;
    try {
      open = await store.openEntryOf(title);
    } on Object {
      return const DownloadWillRetry('storage');
    }
    if (open != null && !open.hasFiles) {
      if (open.isPreparing) {
        // A second tap: the same entry, the same poll, nothing new.
        return _joinPoll(title, open);
      }
      // Stopped while preparing: a tap is "Try again" (a new 30 minutes).
      PreparingEntry? again;
      try {
        if (await store.restart(open.entryId, at: _clock.now())) {
          again = await store.openEntryOf(title);
        }
      } on Object {
        return const DownloadWillRetry('storage');
      }
      if (again != null && again.isPreparing) return _joinPoll(title, again);
    }
    final since = _clock.now();
    final fetched = await _fetch(title, CancelToken());
    if (downloadPrepareWait(fetched) == null) {
      return _enqueueAs(title, bookTitle, author, fetched, coverUrl);
    }
    // The first still-preparing answer creates the entry.
    final PreparingEntry created;
    try {
      created = await store.begin(
        title,
        bookTitle: bookTitle,
        author: author,
        detail: fetched is StartDescriptorFailed ? fetched.preparing : null,
        coverUrl: coverUrl,
        at: since,
      );
    } on Object {
      return const DownloadWillRetry('storage');
    }
    if (created.hasFiles) {
      return DownloadStarted(entryId: created.entryId, alreadyQueued: true);
    }
    return _startPoll(title, created, first: fetched);
  }

  /// The running poll of [entry], or a new one that calls at once.
  Future<DownloadStartOutcome> _joinPoll(
    PluginTitle title,
    PreparingEntry entry,
  ) => _polls[entry.entryId]?.done ?? _startPoll(title, entry);

  /// Starts the poll of [entry]; [first] is an answer already in hand (the
  /// one that created the entry), so no call is made before its wait.
  Future<DownloadStartOutcome> _startPoll(
    PluginTitle title,
    PreparingEntry entry, {
    StartDescriptorResult? first,
  }) {
    final poll = _Poll(entry.entryId, _key(title));
    _polls[entry.entryId] = poll;
    poll.done = _pollLoop(title, entry, poll, first).whenComplete(() {
      poll.wait.cancel();
      if (identical(_polls[entry.entryId], poll)) _polls.remove(entry.entryId);
    });
    return poll.done;
  }

  /// The wait of one stored entry: ask, keep the detail, sleep, and again,
  /// until a descriptor, a failure, Cancel (or the entry's removal) or the
  /// cap counted from the entry's `enqueued_at`.
  Future<DownloadStartOutcome> _pollLoop(
    PluginTitle title,
    PreparingEntry entry,
    _Poll poll,
    StartDescriptorResult? first,
  ) async {
    final store = _preparing!;
    final key = _key(title);
    final deadline = entry.enqueuedAt.add(DownloadLimits.downloadPrepareCap);
    var result = first;
    // The last figure of the provider (task 7.6, design D15): see [_unlessFalling].
    var lastFigure = entry.detail?.progress;
    // What the row shows, and since when its percent is the same (task 7.9).
    var shown = entry.detail;
    var figureSince = entry.figureSince;
    if (result == null) {
      _status[key] = DownloadPreparing(
        since: entry.enqueuedAt,
        nextCallAt: _clock.now(),
        preparing: entry.detail,
        figureSince: entry.figureSince,
      );
      _changed(title);
    }
    while (true) {
      if (result == null) {
        final online = _connectivity;
        if (online != null &&
            !await poll.wait.untilOnline(online, _onlineChanges, _clock)) {
          return const DownloadPrepareCancelled();
        }
        // Cancel in the Downloads tab, or the plugin's removal, took the
        // entry away: no further call.
        if (!await _isPreparing(store, entry.entryId) || poll.wait.cancelled) {
          return const DownloadPrepareCancelled();
        }
        final cancel = CancelToken();
        poll.wait.call = cancel;
        result = await _fetch(title, cancel);
      }
      // A call that was in flight at Cancel: its answer is ignored.
      if (poll.wait.cancelled) return const DownloadPrepareCancelled();
      final delay = downloadPrepareWait(result);
      if (delay == null) {
        poll.finishing = true;
        return _enqueueAs(
          title,
          entry.title,
          entry.author,
          result,
          entry.coverUrl,
          entry: entry,
        );
      }
      final answered = result is StartDescriptorFailed
          ? result.preparing
          : null;
      final detail = _unlessFalling(answered, lastFigure);
      lastFigure = answered?.progress ?? lastFigure;
      final now = _clock.now();
      figureSince = preparingFigureSince(
        detail,
        at: now,
        before: shown,
        since: figureSince,
      );
      shown = detail;
      if (!now.isBefore(deadline)) return _tooLong(poll, entry);
      var next = now.add(delay);
      // No call at or after the cap: the last wait ends at the cap.
      final last = !next.isBefore(deadline);
      if (last) next = deadline;
      _status[key] = DownloadPreparing(
        since: entry.enqueuedAt,
        nextCallAt: next,
        preparing: detail,
        figureSince: figureSince,
      );
      try {
        if (!await store.update(
          entry.entryId,
          detail,
          figureSince: figureSince,
        )) {
          return const DownloadPrepareCancelled();
        }
      } on Object {
        // The detail is not kept this time; the wait goes on.
      }
      if (poll.wait.cancelled) return const DownloadPrepareCancelled();
      _changed(title);
      if (!await poll.wait.sleep(_clock, next.difference(now))) {
        return const DownloadPrepareCancelled();
      }
      if (last) return _tooLong(poll, entry);
      result = null;
    }
  }

  /// [detail] without its figure when that is lower than [last], the figure
  /// before it (task 7.6, design D15). A provider can report the progress of
  /// a first step (its metadata, its move to its storage) before the one of
  /// fetching the files; the plugin hides the cases it knows, and this is
  /// the rule for any it does not: a row's figure never runs backwards. The
  /// earlier, higher figure is NOT held (a bar stuck at 99% for minutes says
  /// nothing) and the lower one is not shown as if it were the same bar: the
  /// row reads "Waiting for it to prepare the files" for that poll, and the
  /// next figure that is not lower than the new one shows again. A stopped
  /// fetch ([PreparingDetail.isStopped]) keeps its figure: it says where the
  /// provider stands, and without it the row would say "Waiting in its queue".
  static PreparingDetail? _unlessFalling(
    PreparingDetail? detail,
    double? last,
  ) {
    final progress = detail?.progress;
    if (detail == null ||
        progress == null ||
        last == null ||
        progress >= last ||
        detail.isStopped) {
      return detail;
    }
    return PreparingDetail(provider: detail.provider, stage: detail.stage);
  }

  /// Whether the queue still holds [entryId] as `preparing` (true when it
  /// cannot be read: the wait goes on).
  Future<bool> _isPreparing(PreparingEntries store, String entryId) async {
    try {
      return (await store.preparing()).any((e) => e.entryId == entryId);
    } on Object {
      return true;
    }
  }

  Future<DownloadStartOutcome> _tooLong(
    _Poll poll,
    PreparingEntry entry,
  ) async {
    poll.finishing = true;
    await _failEntry(
      entry,
      reason: prepareTooLongReason,
      fix: PluginSettingsAttentionFix.retryAndSettings,
    );
    return const DownloadPrepareTooLong();
  }

  Future<void> _removeEntry(PreparingEntry? entry) async {
    final store = _preparing;
    if (entry == null || store == null) return;
    try {
      await store.remove(entry.entryId);
    } on Object {
      // A leftover entry is removed with Cancel or by the user.
    }
  }

  /// Resumes the polls of the queue's `preparing` entries, each with one
  /// call at once (call at app start, after the download pipeline is up),
  /// and follows the queue from then on. Never throws.
  @override
  Future<void> resumePreparing() => _sync();

  void _requestSync() {
    if (_disposed) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    unawaited(_sync());
  }

  /// Brings the polls in line with the queue: an entry that is no longer
  /// preparing ends its poll; a preparing entry with no poll gets one.
  Future<void> _sync() async {
    final store = _preparing;
    if (store == null || _disposed) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _syncAgain = false;
        final List<PreparingEntry> entries;
        try {
          entries = await store.preparing();
        } on Object {
          return;
        }
        if (_disposed) return;
        await _forgetStoppedWaits(store);
        if (_disposed) return;
        final ids = {for (final e in entries) e.entryId};
        for (final poll in _polls.values.toList()) {
          if (!poll.finishing &&
              !poll.wait.cancelled &&
              !ids.contains(poll.entryId)) {
            poll.wait.cancel();
          }
        }
        for (final e in entries) {
          final key = '${e.pluginId}\u0000${e.itemId}';
          if (_polls.containsKey(e.entryId) || _running.containsKey(key)) {
            continue;
          }
          String? name;
          try {
            name = await _pluginNameOf?.call(e.pluginId);
          } on Object {
            name = null;
          }
          if (_disposed || _polls.containsKey(e.entryId)) continue;
          final title = PluginTitle(
            pluginId: e.pluginId,
            pluginName: name ?? e.pluginId,
            sourceId: e.itemId,
          );
          unawaited(_resumed(title, e));
        }
      } while (_syncAgain);
    } finally {
      _syncing = false;
    }
  }

  /// "This is taking longer than usual" belongs to a stopped entry in the
  /// queue: once that entry is gone (Remove in the Downloads tab, the
  /// plugin's removal) the screen offers Download again.
  Future<void> _forgetStoppedWaits(PreparingEntries store) async {
    for (final title in _stoppedTitles.values.toList()) {
      final key = _key(title);
      if (_running.containsKey(key)) continue;
      final PreparingEntry? open;
      try {
        open = await store.openEntryOf(title);
      } on Object {
        continue;
      }
      if (open != null) continue;
      _stoppedTitles.remove(key);
      if (_status[key] is! DownloadPrepareTooLong) continue;
      _status.remove(key);
      _changed(title);
    }
  }

  /// A poll that no [start] owns (after a restart, or "Try again" in the
  /// Downloads tab): its end is recorded like a start's.
  Future<void> _resumed(PluginTitle title, PreparingEntry entry) async {
    final outcome = await _startPoll(title, entry);
    final key = _key(title);
    if (outcome is DownloadPrepareCancelled) {
      _status.remove(key);
    } else {
      _status[key] = outcome;
      if (outcome is DownloadPrepareTooLong) _stoppedTitles[key] = title;
    }
    _changed(title);
  }

  Future<DownloadStartOutcome> _enqueue(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    StartDescriptorResult fetched,
    Uri? coverUrl, {
    PreparingEntry? entry,
  }) async {
    final author = authors.isEmpty ? null : authors.join(', ');
    return _enqueueAs(
      title,
      bookTitle,
      author,
      fetched,
      coverUrl,
      entry: entry,
    );
  }

  /// A failed answer of a download that has a preparing entry: the entry
  /// needs attention with the fix of the failure (design D15).
  Future<void> _failEntry(
    PreparingEntry? entry, {
    required String reason,
    required String fix,
  }) async {
    final store = _preparing;
    if (entry == null || store == null) return;
    try {
      await store.fail(entry.entryId, reason: reason, fix: fix);
    } on Object {
      // The entry stays as it is; the next start meets it again.
    }
  }

  Future<DownloadStartOutcome> _enqueueAs(
    PluginTitle title,
    String bookTitle,
    String? author,
    StartDescriptorResult fetched,
    Uri? coverUrl, {
    PreparingEntry? entry,
  }) async {
    final DownloadDescriptor descriptor;
    switch (fetched) {
      case StartDescriptorFailed(
        :final code,
        :final reason,
        :final pluginHasAccount,
      ):
        final settings = PluginSettingsFailure.of(
          code,
          pluginHasAccount: pluginHasAccount,
          reason: reason,
        );
        if (settings != null) {
          // The reason codes of a refresh failure of such a plugin, so the
          // Downloads row words it the same way.
          await _failEntry(
            entry,
            reason: 'plugin-settings-$code',
            fix: code == 'auth-required'
                ? PluginSettingsAttentionFix.settingsOnly
                : PluginSettingsAttentionFix.retryAndSettings,
          );
          return DownloadNeedsPluginSettings(settings, reason: reason);
        }
        if (isDescriptorRejection(code, reason)) {
          await _removeEntry(entry);
          return DownloadDescriptorRejected(
            reason ?? DownloadLimits.rejectionCode,
            DownloadStartStrings.rejected,
          );
        }
        await _failEntry(entry, reason: code, fix: DownloadManager.retryFix);
        return DownloadWillRetry(code, reason: reason);
      case StartDescriptorFetched(descriptor: final d):
        descriptor = d;
    }
    // Before anything is stored: a refused descriptor leaves no entry and no
    // key.
    final violation = checkDownloadDescriptor(descriptor);
    if (violation != null) {
      await _removeEntry(entry);
      return DownloadDescriptorRejected(violation.code, violation.userMessage);
    }
    final playback = downloadPlaybackFromDescriptor(descriptor);
    final request = DownloadRequest(
      pluginId: title.pluginId,
      itemId: title.sourceId,
      title: bookTitle,
      author: author,
      kind: DownloadKind.audiobook,
      descriptor: descriptor,
      metadataJson: jsonEncode({
        'sourceUrl': pluginBookSourceUrl(title.pluginId, title.sourceId),
        // The plugin's cover address (public, no secret): the hand-off asks
        // the host's checked cover fetcher for it once the book is in the
        // library. Never fetched here.
        downloadCoverUrlKey: ?coverUrl?.toString(),
        // What the descriptor says about chapters and lengths, so a book
        // played while it downloads shows them; absent when the plugin gave
        // nothing usable.
        downloadPlaybackKey: ?playback,
        // One chapter per file: the chapter titles name the files in the
        // library at hand-over (never the staged file names).
        downloadFileTitlesKey: ?downloadFileTitlesFromDescriptor(descriptor),
      }),
    );
    final store = _preparing;
    final EnqueueOutcome? enqueued;
    try {
      // A preparing entry gets its files in one transaction (same id, same
      // book id); otherwise the manager enqueues (and merges a repeat).
      enqueued = entry != null && store != null
          ? await store.attach(entry.entryId, request)
          : await _manager.enqueue(request);
    } on Object {
      await _failEntry(entry, reason: 'storage', fix: DownloadManager.retryFix);
      return const DownloadWillRetry('storage');
    }
    if (enqueued == null) return const DownloadPrepareCancelled();
    final DownloadEntry queued;
    final bool merged;
    switch (enqueued) {
      case EnqueueRejected(:final violation):
        return DownloadDescriptorRejected(
          violation.code,
          violation.userMessage,
        );
      case EnqueueAccepted(:final record):
        queued = record.entry;
        merged = false;
      case EnqueueMerged(:final existing):
        queued = existing;
        merged = true;
    }
    final keys = _keys;
    if (keys != null && descriptor.contentKey != null) {
      try {
        await keys.save(queued.bookId, title, descriptor);
      } on Object {
        // The entry stays; the retry merges into it and saves the key again.
        return const DownloadWillRetry('secure-storage');
      }
    }
    _onEnqueued?.call(title);
    return DownloadStarted(entryId: queued.id, alreadyQueued: merged);
  }

  /// Stops every preparing wait (as a process exit would) and closes
  /// [changes].
  void dispose() {
    _disposed = true;
    unawaited(_storeChanges?.cancel());
    for (final wait in _waits.values.toList()) {
      wait.cancel();
    }
    for (final poll in _polls.values.toList()) {
      poll.wait.cancel();
    }
    unawaited(_changes.close());
  }
}

/// One running poll of a stored preparing entry.
final class _Poll {
  _Poll(this.entryId, this.titleKey);

  final String entryId;
  final String titleKey;
  final wait = _PrepareWait();

  /// The poll has a final answer in hand and is writing it: the queue
  /// leaving `preparing` is its own doing, not a Cancel.
  bool finishing = false;

  late final Future<DownloadStartOutcome> done;
}

/// The wait of one preparing start: its timer, the call in flight, and
/// whether Cancel was tapped. In memory only.
final class _PrepareWait {
  bool cancelled = false;
  CancelToken? call;
  Timer? _timer;
  Completer<bool>? _sleeping;

  /// Completes with true after [delay] on [clock], false when cancelled.
  Future<bool> sleep(Clock clock, Duration delay) {
    if (cancelled) return Future.value(false);
    final done = Completer<bool>();
    _sleeping = done;
    _timer = clock.schedule(delay, () {
      if (!done.isCompleted) done.complete(true);
    });
    return done.future;
  }

  /// Completes with true when [connectivity] says online (at once if it
  /// does), false when cancelled. Rechecks on [changes] and, as a safety
  /// net, every [DownloadLimits.downloadPrepareMinWait] on [clock].
  Future<bool> untilOnline(
    ConnectivityPort connectivity,
    Stream<bool>? changes,
    Clock clock,
  ) async {
    while (!cancelled) {
      if (connectivity.isOnline) return true;
      final done = Completer<bool>();
      _sleeping = done;
      final sub = changes?.listen((_) {
        if (!done.isCompleted) done.complete(true);
      });
      _timer = clock.schedule(DownloadLimits.downloadPrepareMinWait, () {
        if (!done.isCompleted) done.complete(true);
      });
      final cancelledMeanwhile = !await done.future;
      _timer?.cancel();
      // Not awaited: a subscription's cancel future only completes once real
      // time passes when this runs on a fake-async zone (tests).
      unawaited(sub?.cancel());
      if (cancelledMeanwhile) return false;
    }
    return false;
  }

  void cancel() {
    cancelled = true;
    _timer?.cancel();
    call?.cancel();
    final sleeping = _sleeping;
    if (sleeping != null && !sleeping.isCompleted) sleeping.complete(false);
  }
}
