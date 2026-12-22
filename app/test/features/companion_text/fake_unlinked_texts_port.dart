// A fake of the Unlinked texts list's port for tests (task TXT-122): holds the
// list, records every action, and lets a test hold an action open.
import 'dart:async';

import 'package:golpo/features/companion_text/unlinked/unlinked_texts_port.dart';

class FakeUnlinkedTextsPort implements UnlinkedTextsPort {
  FakeUnlinkedTextsPort([List<UnlinkedText> texts = const []])
    : _texts = List.of(texts);

  List<UnlinkedText> _texts;
  final _changes = StreamController<List<UnlinkedText>>.broadcast();

  /// The audiobooks with no text, for the Link picker.
  final books = <LinkableBook>[];

  /// Every action as `delete:ID` or `link:ID:BOOKID`.
  final calls = <String>[];

  /// What the actions answer.
  UnlinkedOutcome linkResult = UnlinkedOutcome.done;
  UnlinkedOutcome deleteResult = UnlinkedOutcome.done;

  /// When set, actions wait for it (to test a double tap).
  Completer<void>? hold;

  List<UnlinkedText> get texts => List.unmodifiable(_texts);

  /// Replaces the list and tells the screen.
  void setTexts(List<UnlinkedText> texts) {
    _texts = List.of(texts);
    _changes.add(List.of(_texts));
  }

  /// Closes the change stream (call from a tear-down).
  Future<void> close() => _changes.close();

  @override
  Stream<List<UnlinkedText>> watch() async* {
    yield List.of(_texts);
    yield* _changes.stream;
  }

  @override
  Future<List<LinkableBook>> booksWithoutText() async => List.of(books);

  @override
  Future<UnlinkedOutcome> link(String textId, String bookId) async {
    calls.add('link:$textId:$bookId');
    await hold?.future;
    if (linkResult == UnlinkedOutcome.done) {
      _texts.removeWhere((t) => t.id == textId);
      setTexts(_texts);
    }
    return linkResult;
  }

  @override
  Future<UnlinkedOutcome> delete(String textId) async {
    calls.add('delete:$textId');
    await hold?.future;
    if (deleteResult == UnlinkedOutcome.done) {
      _texts.removeWhere((t) => t.id == textId);
      setTexts(_texts);
    }
    return deleteResult;
  }
}
