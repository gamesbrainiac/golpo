// The types of the Settings > Unlinked texts list's port (add-companion-texts
// task 1.22; spec companion-texts "Unlinked texts on this device"), apart from
// its provider so the composition can implement the port without an import
// cycle. `unlinked_texts_port.dart` exports them.

/// One text on the device that no audiobook is linked to.
final class UnlinkedText {
  const UnlinkedText({
    required this.id,
    required this.title,
    required this.format,
    required this.sizeBytes,
  });

  /// The text's id; names its folder and row.
  final String id;

  /// Display title, plain text.
  final String title;

  /// Format label as the card words it: "EPUB", "MOBI" or "TXT".
  final String format;

  /// Size of the stored file in bytes.
  final int sizeBytes;
}

/// An audiobook in the library that has no companion text: a target for Link.
final class LinkableBook {
  const LinkableBook({required this.bookId, required this.title});

  final String bookId;
  final String title;
}

/// The result of a link or delete action.
enum UnlinkedOutcome {
  /// Done; the list stream carries the change.
  done,

  /// The text is no longer on the device (or is linked now).
  notFound,

  /// It failed and changed nothing.
  failed,
}

/// The app-facing interface of the Unlinked texts list.
abstract interface class UnlinkedTextsPort {
  /// The unlinked texts, live; emits the current list first and again after
  /// every change (link, delete, or a change made elsewhere).
  Stream<List<UnlinkedText>> watch();

  /// The audiobooks with no companion text, for the Link picker.
  Future<List<LinkableBook>> booksWithoutText();

  /// Links the unlinked text [textId] to [bookId] (no copy, no download).
  Future<UnlinkedOutcome> link(String textId, String bookId);

  /// Deletes the unlinked text [textId]: its file and everything kept for it.
  Future<UnlinkedOutcome> delete(String textId);
}
