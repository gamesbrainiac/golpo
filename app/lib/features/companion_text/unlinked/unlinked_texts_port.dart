// The app-facing port of the Settings > Unlinked texts list (add-companion-texts
// task 1.22; spec companion-texts "Unlinked texts on this device"). The
// production port is `ServiceUnlinkedTextsPort` over the app's
// `CompanionTextService` (task 1.28, `companion_text_composition.dart`).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';

export 'package:golpo/features/companion_text/unlinked/unlinked_texts_types.dart';

/// The port the list uses: the app's `ServiceUnlinkedTextsPort`, reached
/// through the companion text composition of this scope (each call waits for
/// it). Tests override it.
final unlinkedTextsPortProvider = Provider<UnlinkedTextsPort>(
  (ref) => DeferredUnlinkedTextsPort(
    ref.watch(companionTextCompositionProvider.future),
  ),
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
