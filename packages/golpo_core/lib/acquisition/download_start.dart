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

/// The words of the download step.
abstract final class DownloadStartStrings {
  /// After the entry was queued.
  static const added = 'Added to downloads';

  /// The acquisition worked, the download step did not.
  static const willRetry = 'You own this title. Download will retry.';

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
}

/// The one implementation of [DownloadStarter].
final class AcquisitionEnqueuer implements DownloadStarter {
  AcquisitionEnqueuer({
    required this._descriptors,
    required this._manager,
    this._keys,
    this._onEnqueued,
    this._clock = const SystemClock(),
  });

  final DownloadDescriptorPort _descriptors;
  final DownloadEnqueueSink _manager;
  final DownloadKeyWriter? _keys;

  /// Times the waits of a preparing download and its cap.
  final Clock _clock;

  /// Called once per title when its entry is queued: the wiring passes
  /// `PendingAcquisitions.forget`. Never called on a failure, so the pending
  /// record survives until the download step worked.
  final void Function(PluginTitle title)? _onEnqueued;

  final _status = <String, DownloadStartOutcome>{};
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
    final wait = _waits[_key(title)];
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
  ) async {
    final key = _key(title);
    final since = _clock.now();
    final deadline = since.add(DownloadLimits.downloadPrepareCap);
    _PrepareWait? wait;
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
        _status[key] = DownloadPreparing(
          since: since,
          nextCallAt: next,
          preparing: fetched is StartDescriptorFailed
              ? fetched.preparing
              : null,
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

  Future<DownloadStartOutcome> _enqueue(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
    StartDescriptorResult fetched,
    Uri? coverUrl,
  ) async {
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
          return DownloadNeedsPluginSettings(settings, reason: reason);
        }
        return isDescriptorRejection(code, reason)
            ? DownloadDescriptorRejected(
                reason ?? DownloadLimits.rejectionCode,
                DownloadStartStrings.rejected,
              )
            : DownloadWillRetry(code, reason: reason);
      case StartDescriptorFetched(descriptor: final d):
        descriptor = d;
    }
    // Before anything is stored: a refused descriptor leaves no entry and no
    // key.
    final violation = checkDownloadDescriptor(descriptor);
    if (violation != null) {
      return DownloadDescriptorRejected(violation.code, violation.userMessage);
    }
    final playback = downloadPlaybackFromDescriptor(descriptor);
    final EnqueueOutcome enqueued;
    try {
      enqueued = await _manager.enqueue(
        DownloadRequest(
          pluginId: title.pluginId,
          itemId: title.sourceId,
          title: bookTitle,
          author: authors.isEmpty ? null : authors.join(', '),
          kind: DownloadKind.audiobook,
          descriptor: descriptor,
          metadataJson: jsonEncode({
            'sourceUrl': pluginBookSourceUrl(title.pluginId, title.sourceId),
            // The plugin's cover address (public, no secret): the hand-off
            // asks the host's checked cover fetcher for it once the book is
            // in the library. Never fetched here.
            downloadCoverUrlKey: ?coverUrl?.toString(),
            // What the descriptor says about chapters and lengths, so a
            // book played while it downloads shows them; absent when the
            // plugin gave nothing usable.
            downloadPlaybackKey: ?playback,
            // One chapter per file: the chapter titles name the files in
            // the library at hand-over (never the staged file names).
            downloadFileTitlesKey: ?downloadFileTitlesFromDescriptor(
              descriptor,
            ),
          }),
        ),
      );
    } on Object {
      return const DownloadWillRetry('storage');
    }
    final DownloadEntry entry;
    final bool merged;
    switch (enqueued) {
      case EnqueueRejected(:final violation):
        return DownloadDescriptorRejected(
          violation.code,
          violation.userMessage,
        );
      case EnqueueAccepted(:final record):
        entry = record.entry;
        merged = false;
      case EnqueueMerged(:final existing):
        entry = existing;
        merged = true;
    }
    final keys = _keys;
    if (keys != null && descriptor.contentKey != null) {
      try {
        await keys.save(entry.bookId, title, descriptor);
      } on Object {
        // The entry stays; the retry merges into it and saves the key again.
        return const DownloadWillRetry('secure-storage');
      }
    }
    _onEnqueued?.call(title);
    return DownloadStarted(entryId: entry.id, alreadyQueued: merged);
  }

  /// Stops every preparing wait (as a process exit would) and closes
  /// [changes].
  void dispose() {
    for (final wait in _waits.values.toList()) {
      wait.cancel();
    }
    unawaited(_changes.close());
  }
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

  void cancel() {
    cancelled = true;
    _timer?.cancel();
    call?.cancel();
    final sleeping = _sleeping;
    if (sleeping != null && !sleeping.isCompleted) sleeping.complete(false);
  }
}
