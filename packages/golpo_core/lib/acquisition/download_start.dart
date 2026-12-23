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
library;

import 'dart:async';
import 'dart:convert';

import '../library/db/tables.dart' show DownloadKind;
import '../src/downloads/downloads.dart';
import '../src/plugins/contracts/download_descriptor.dart';
import '../src/search/cancel_token.dart';
import '../src/search/library_duplicate.dart' show pluginBookSourceUrl;
import 'acquisition_ports.dart';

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
  const StartDescriptorFailed(this.code, {this.reason});

  final String code;
  final String? reason;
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
  });

  /// The last outcome for [title], or null when none was started.
  DownloadStartOutcome? statusOf(PluginTitle title);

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
  });

  final DownloadDescriptorPort _descriptors;
  final DownloadEnqueueSink _manager;
  final DownloadKeyWriter? _keys;

  /// Called once per title when its entry is queued: the wiring passes
  /// `PendingAcquisitions.forget`. Never called on a failure, so the pending
  /// record survives until the download step worked.
  final void Function(PluginTitle title)? _onEnqueued;

  final _status = <String, DownloadStartOutcome>{};
  final _running = <String, Future<DownloadStartOutcome>>{};
  final _changes = StreamController<PluginTitle>.broadcast();

  static String _key(PluginTitle t) => '${t.pluginId}\u0000${t.sourceId}';

  @override
  Stream<PluginTitle> get changes => _changes.stream;

  @override
  DownloadStartOutcome? statusOf(PluginTitle title) => _status[_key(title)];

  @override
  Future<DownloadStartOutcome> start(
    PluginTitle title, {
    required String bookTitle,
    List<String> authors = const [],
  }) {
    final key = _key(title);
    // A title that was started before is NOT answered from memory: its entry
    // may be gone (cancelled, removed), and "Added to downloads" must only
    // follow a stored entry. The manager merges a repeat into an open entry,
    // so asking again is safe (tablet run of 2026-12-23).
    return _running[key] ??= _run(title, bookTitle, authors).whenComplete(() {
      _running.remove(key);
    });
  }

  /// Starts the step again for every title whose last outcome was
  /// [DownloadWillRetry] (for example when the network returns). Titles that
  /// need a title text use [bookTitles].
  Future<void> retryAll(Map<PluginTitle, String> bookTitles) async {
    for (final entry in bookTitles.entries) {
      if (_status[_key(entry.key)] is DownloadWillRetry) {
        await start(entry.key, bookTitle: entry.value);
      }
    }
  }

  Future<DownloadStartOutcome> _run(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
  ) async {
    final outcome = await _attempt(title, bookTitle, authors);
    _status[_key(title)] = outcome;
    if (!_changes.isClosed) _changes.add(title);
    return outcome;
  }

  Future<DownloadStartOutcome> _attempt(
    PluginTitle title,
    String bookTitle,
    List<String> authors,
  ) async {
    StartDescriptorResult fetched;
    try {
      fetched = await _descriptors.fetch(title, CancelToken());
    } on Object {
      fetched = const StartDescriptorFailed('exception');
    }
    final DownloadDescriptor descriptor;
    switch (fetched) {
      case StartDescriptorFailed(:final code, :final reason):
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

  /// Closes [changes].
  void dispose() {
    unawaited(_changes.close());
  }
}
