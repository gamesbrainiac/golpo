// The app-facing port of the Settings > Unlinked texts list (add-companion-texts
// task 1.22; spec companion-texts "Unlinked texts on this device"). The
// production port over `CompanionTextService` is supplied by the later wiring
// task; until then the unwired stub shows the empty state.
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// The port the list uses. UNWIRED: an empty list, no books to link to and
/// every action answers [UnlinkedOutcome.notFound]. The wiring task overrides
/// it with a port over `CompanionTextService`: `watch` from the unlinked
/// texts query (`unlinkedTexts()`, re-read on each change) mapped to
/// [UnlinkedText] (`CompanionTextLink.title`, `format.wireName` upper-cased,
/// `size`); `booksWithoutText` from the library books that have no
/// `companion_texts` row; `link` from `linkUnlinkedText(textId, bookId:)`;
/// `delete` from `deleteUnlinkedText(textId)`.
final unlinkedTextsPortProvider = Provider<UnlinkedTextsPort>(
  (ref) => const UnwiredUnlinkedTextsPort(),
);

/// The live list for the screen.
final unlinkedTextsProvider = StreamProvider.autoDispose<List<UnlinkedText>>(
  (ref) => ref.watch(unlinkedTextsPortProvider).watch(),
);

/// UNWIRED: no texts, no books, every action refused.
final class UnwiredUnlinkedTextsPort implements UnlinkedTextsPort {
  const UnwiredUnlinkedTextsPort();

  @override
  Stream<List<UnlinkedText>> watch() => Stream.value(const []);

  @override
  Future<List<LinkableBook>> booksWithoutText() async => const [];

  @override
  Future<UnlinkedOutcome> link(String textId, String bookId) async =>
      UnlinkedOutcome.notFound;

  @override
  Future<UnlinkedOutcome> delete(String textId) async =>
      UnlinkedOutcome.notFound;
}
