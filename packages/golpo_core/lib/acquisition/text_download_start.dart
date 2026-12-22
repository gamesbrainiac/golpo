/// Starting a text download for a book (add-companion-texts task 1.17): the
/// plugin's `getTextDownload` descriptor (fetched and validated by the host
/// gateway, the same path audiobooks use), then ONE entry of kind `text` in
/// the download manager, targeted at the book. The manager enforces the
/// allowlist, HTTPS, size and checksum; nothing here touches the network.
library;

import 'dart:async';

import '../library/db/tables.dart' show DownloadKind;
import '../src/downloads/download_manager.dart';
import '../src/downloads/text_download_mapping.dart';
import '../src/plugins/contracts/text_item.dart';
import '../src/search/cancel_token.dart';
import 'download_start.dart';

/// One text the user chose, for one audiobook.
final class TextDownloadChoice {
  const TextDownloadChoice({
    required this.pluginId,
    required this.itemId,
    required this.format,
    required this.bookId,
    required this.bookTitle,
    this.offeredSizeBytes,
  });

  final String pluginId;
  final String itemId;
  final TextFormat format;

  /// The size the search result showed, when it did.
  final int? offeredSizeBytes;

  /// The audiobook the text is for.
  final String bookId;
  final String bookTitle;
}

/// Fetches the validated text descriptor (host side: `getTextDownload`).
abstract interface class TextDescriptorPort {
  /// Must not throw; anything thrown counts as a retryable failure. A
  /// success is already mapped with [textDescriptorToDownload].
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  );
}

/// What a text download start came to.
sealed class TextDownloadStart {
  const TextDownloadStart();
}

/// The text is in the download queue, for this book.
final class TextDownloadQueued extends TextDownloadStart {
  const TextDownloadQueued({
    required this.entryId,
    required this.alreadyQueued,
  });

  final String entryId;

  /// The same text was already downloading for this book.
  final bool alreadyQueued;
}

/// The download could not be queued now; trying again may work.
final class TextDownloadWillRetry extends TextDownloadStart {
  const TextDownloadWillRetry(this.code, {this.reason});

  final String code;
  final String? reason;
}

/// The descriptor was refused (nothing was stored).
final class TextDownloadRefused extends TextDownloadStart {
  const TextDownloadRefused(this.code, this.message);

  final String code;
  final String message;
}

/// The same title is already downloading for ANOTHER audiobook.
final class TextDownloadForOtherBook extends TextDownloadStart {
  const TextDownloadForOtherBook();
}

/// The one starter of text downloads.
final class TextDownloadStarter {
  TextDownloadStarter({required this._descriptors, required this._manager});

  final TextDescriptorPort _descriptors;
  final DownloadEnqueueSink _manager;
  final _running = <String, Future<TextDownloadStart>>{};

  /// Starts [choice]. A second call for the same book and title while the
  /// first runs shares it (a double tap enqueues once). Never throws.
  Future<TextDownloadStart> start(TextDownloadChoice choice) {
    final key =
        '${choice.bookId}\u0000${choice.pluginId}\u0000${choice.itemId}';
    return _running[key] ??= _run(choice).whenComplete(() {
      _running.remove(key);
    });
  }

  Future<TextDownloadStart> _run(TextDownloadChoice choice) async {
    StartDescriptorResult fetched;
    try {
      fetched = await _descriptors.fetch(choice, CancelToken());
    } on Object {
      fetched = const StartDescriptorFailed('exception');
    }
    switch (fetched) {
      case StartDescriptorFailed(:final code, :final reason):
        return isDescriptorRejection(code, reason)
            ? TextDownloadRefused(
                reason ?? 'invalid-descriptor',
                DownloadStartStrings.rejected,
              )
            : TextDownloadWillRetry(code, reason: reason);
      case StartDescriptorFetched(:final descriptor):
        final EnqueueOutcome enqueued;
        try {
          enqueued = await _manager.enqueue(
            DownloadRequest(
              pluginId: choice.pluginId,
              itemId: choice.itemId,
              title: 'Text for ${choice.bookTitle}',
              kind: DownloadKind.text,
              targetBookId: choice.bookId,
              descriptor: descriptor,
              metadataJson: TextDownloadMetadata(
                format: choice.format,
                offeredSizeBytes: choice.offeredSizeBytes,
              ).encode(),
            ),
          );
        } on Object {
          return const TextDownloadWillRetry('storage');
        }
        return switch (enqueued) {
          EnqueueRejected(:final violation) => TextDownloadRefused(
            violation.code,
            violation.userMessage,
          ),
          EnqueueAccepted(:final record) => TextDownloadQueued(
            entryId: record.entry.id,
            alreadyQueued: false,
          ),
          EnqueueMerged(:final existing) =>
            existing.targetBookId == choice.bookId
                ? TextDownloadQueued(entryId: existing.id, alreadyQueued: true)
                : const TextDownloadForOtherBook(),
        };
    }
  }
}
