/// The `text` hand-off handler (add-companion-texts task 1.18; design
/// "Downloading a text through the host"; add-search-and-downloads D14).
///
/// A finished, verified text entry (allowlist, HTTPS, size, checksum and
/// descriptor refresh were all done by the download manager, unchanged) is
/// handed to [CompanionTextService.link] with the staged file and the
/// entry's `targetBookId`:
///
/// * linked, or the book already holds the text of this very entry (a
///   repeat after a crash, key = entry id): confirmed. The staged copy is
///   deleted (the service copied it), so nothing is orphaned;
/// * a transient failure (storage or worker failure, cancelled ingest):
///   tried again after [transferRetryDelay] with the staged file kept and
///   nothing downloaded again; when the retries are used up the entry needs
///   attention;
/// * a file that will never ingest (DRM, unsupported, too large, unsafe,
///   unreadable): [HandoffRefused] with a plain code and the `remove` fix
///   (no retry loop);
/// * no space: [handoffStorageFullCode] with [handoffStorageFullFix];
/// * the target book is gone, or the entry has no target: [textBookGoneCode]
///   with the `remove` fix (the service has no way to store an unlinked text
///   from a download yet).
///
/// A confirmed replacement: the Link a text flow asks the user before
/// anything is downloaded, so the handler links with `replace: true`; the
/// replaced text stays on the device as an unlinked text.
///
/// Text entries are quiet: see [DownloadKindSurfaces.postsSurfaces].
library;

import 'dart:async';

import '../../library/db/tables.dart' show DownloadKind;
import '../../library/import/import_file_system.dart' show ImportFileSystem;
import '../companion/ingest/ingest.dart';
import '../companion/link/link.dart';
import 'audiobook_handoff_handler.dart'
    show HandoffDelay, handoffStorageFullCode, handoffStorageFullFix;
import 'download_manager.dart' show DownloadManager;
import 'handoff_registry.dart';
import 'transfer_retry.dart';

/// Reason: the target audiobook no longer exists (or none was given).
const textBookGoneCode = 'text-book-gone';

/// Reason: the file is protected by DRM.
const textDrmCode = 'text-drm';

/// Reason: the file is not an EPUB, MOBI or TXT.
const textUnsupportedCode = 'text-unsupported';

/// Reason: the file is over the text size limit.
const textTooLargeCode = 'text-too-large';

/// Reason: the archive looks unsafe.
const textUnsafeCode = 'text-unsafe';

/// Reason: the file is damaged, empty or unreadable.
const textUnreadableCode = 'text-unreadable';

/// Fix of every refusal that retrying cannot change: take the entry off the
/// list.
const textRemoveFix = 'remove';

/// What a download kind shows besides its row in the Downloads list.
extension DownloadKindSurfaces on DownloadKind {
  /// Whether the kind may post a progress or finished notification, a Live
  /// Activity, a Play action or an "added to library" announcement. Text
  /// entries are quiet: the Downloads list shows them and nothing else.
  bool get postsSurfaces => this != DownloadKind.text;
}

/// Hands finished texts to the companion text service.
final class TextHandoffHandler implements HandoffHandler {
  TextHandoffHandler({
    required this._service,
    required ImportFileSystem fileSystem,
    HandoffDelay? delay,
  }) : _fs = fileSystem,
       _delay = delay ?? Future<void>.delayed;

  final CompanionTextService _service;
  final ImportFileSystem _fs;
  final HandoffDelay _delay;
  final Map<String, Future<void>> _running = {};

  @override
  Future<void> handOff(HandoffRequest request) {
    // A second call for the same entry (double scheduling) shares the first.
    final key = request.idempotencyKey;
    final running = _running[key];
    if (running != null) return running;
    final future = _run(request);
    _running[key] = future;
    return future.whenComplete(() => _running.remove(key));
  }

  Future<void> _run(HandoffRequest request) async {
    final entry = request.entry;
    final bookId = entry.targetBookId;
    if (bookId == null) {
      throw const HandoffRefused(textBookGoneCode, fix: textRemoveFix);
    }
    if (request.files.length != 1) {
      throw const HandoffRefused(DownloadManager.handoffFailed);
    }
    final path = request.files.single.path;
    var retry = 0;
    while (true) {
      try {
        final existing = await _service.linkOf(bookId);
        if (existing != null &&
            existing.sourceKind == TextSourceKind.plugin &&
            existing.pluginId == entry.pluginId &&
            existing.pluginItemId == entry.itemId) {
          await _release(path);
          return;
        }
        final source = await TextFileSource.stat(_fs, path);
        if (source == null) {
          throw const HandoffRefused(DownloadManager.handoffFailed);
        }
        final outcome = await _service
            .link(
              source,
              bookId: bookId,
              replace: true,
              sourceKind: TextSourceKind.plugin,
              pluginId: entry.pluginId,
              pluginItemId: entry.itemId,
            )
            .outcome;
        switch (outcome) {
          case CompanionLinked():
            await _release(path);
            return;
          case CompanionLinkBookMissing():
            throw const HandoffRefused(textBookGoneCode, fix: textRemoveFix);
          case CompanionLinkNotStored(:final ingest):
            switch (ingest) {
              case TextIngestRefused(:final reason):
                throw HandoffRefused(_refusalCode(reason), fix: textRemoveFix);
              case TextIngestNoSpace():
                throw const HandoffRefused(
                  handoffStorageFullCode,
                  fix: handoffStorageFullFix,
                );
              case _:
                throw const _Transient();
            }
          case _:
            // Needs confirmation or unavailable cannot happen with
            // `replace: true` and a downloaded file.
            throw const HandoffRefused(DownloadManager.handoffFailed);
        }
      } on HandoffRefused {
        rethrow;
      } on Object {
        final wait = transferRetryDelay(++retry);
        if (wait == null) {
          throw const HandoffRefused(DownloadManager.handoffFailed);
        }
        await _delay(wait);
      }
    }
  }

  static String _refusalCode(TextRefusal reason) => switch (reason) {
    TextRefusal.drmProtected => textDrmCode,
    TextRefusal.unknown || TextRefusal.mobiUnsupported => textUnsupportedCode,
    TextRefusal.tooLarge => textTooLargeCode,
    TextRefusal.unsafe || TextRefusal.archiveLimits => textUnsafeCode,
    _ => textUnreadableCode,
  };

  /// Deletes the staged copy once the service holds the text. Best effort:
  /// the launch sweep removes what is left.
  Future<void> _release(String path) async {
    try {
      await _fs.delete(path);
    } on Object {
      // Left for the sweep.
    }
  }
}

final class _Transient implements Exception {
  const _Transient();
}
