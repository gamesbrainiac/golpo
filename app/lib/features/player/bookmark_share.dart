import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shares text through the system share sheet.
///
/// The app has no share package or share channel yet, so the default
/// [bookmarkShareProvider] throws until one is wired. Tests replace it with
/// a fake.
abstract interface class BookmarkShare {
  /// Whether sharing can run on this build. While false, the sheet keeps
  /// its export entry disabled instead of offering an action that fails.
  bool get available;

  /// Offers [text] (a plain text file) to the share sheet; [subject] names it.
  Future<void> shareText(String text, {String? subject});
}

/// The share of the running app. Unwired: see [BookmarkShare].
final bookmarkShareProvider = Provider<BookmarkShare>(
  (ref) => const _UnwiredBookmarkShare(),
);

final class _UnwiredBookmarkShare implements BookmarkShare {
  const _UnwiredBookmarkShare();

  @override
  bool get available => false;

  @override
  Future<void> shareText(String text, {String? subject}) async {
    throw UnimplementedError('share not wired');
  }
}
