import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/platform/share/share_service.dart';
import 'package:path/path.dart' as p;

/// Shares text through the system share sheet.
abstract interface class BookmarkShare {
  /// Whether sharing can run on this build. While false, the sheet keeps
  /// its export entry disabled instead of offering an action that fails.
  bool get available;

  /// Offers [text] (a plain text file) to the share sheet; [subject] names it.
  Future<void> shareText(String text, {String? subject});
}

/// The share of the running app: writes the text to a file in the app's
/// cache and offers it through the [ShareService]; [ShareStaging] removes it
/// at the next share or start.
final bookmarkShareProvider = Provider<BookmarkShare>(
  (ref) => ShareServiceBookmarkShare(
    ref.watch(shareServiceProvider),
    ref.watch(shareStagingProvider),
  ),
);

/// [BookmarkShare] over a [ShareService].
final class ShareServiceBookmarkShare implements BookmarkShare {
  const ShareServiceBookmarkShare(this._service, this._staging);

  final ShareService _service;
  final ShareStaging _staging;

  @override
  bool get available => _service.available;

  @override
  Future<void> shareText(String text, {String? subject}) async {
    final dir = await _staging.prepare();
    final name = _fileName(subject);
    final file = File(p.join(dir, name));
    await file.writeAsString(text);
    // Not removed here: the receiving app may still be reading the file when
    // the share call returns. The next share (or start) sweeps the folder.
    await _service.shareFile(
      file.path,
      mimeType: 'text/plain',
      subject: subject ?? 'Bookmarks',
    );
  }

  static String _fileName(String? subject) {
    final base = (subject ?? 'Bookmarks')
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
        .trim();
    return '${base.isEmpty ? 'Bookmarks' : base} bookmarks.txt';
  }
}
