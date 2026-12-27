/// The Review chapter matches screen's one door to the matcher (task 3.9):
/// the real adapter waits for the companion text composition; tests override
/// [chapterMatchReviewPortProvider] with a fake. No timers, no polling.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo_core/golpo_core.dart';

/// The titles in the screen's header.
final class ChapterReviewHeader {
  /// Creates the header.
  const ChapterReviewHeader({required this.bookTitle, this.textTitle});

  /// The audiobook's title.
  final String bookTitle;

  /// The linked text's title, when known.
  final String? textTitle;
}

/// What the screen needs of the chapter matcher.
abstract interface class ChapterMatchReviewPort {
  /// The titles of the header.
  Future<ChapterReviewHeader> header(String bookId);

  /// The matches of [bookId], brought up to date (the card's own call).
  Future<MatchResult> load(String bookId);

  /// Sets audio chapter [audio] to text chapter [text] (throws
  /// [MatchEditException] when refused).
  Future<MatchEdit> setTextChapter(String bookId, int audio, int text);

  /// Sets audio chapter [audio] to "No match".
  Future<MatchEdit> setNoMatch(String bookId, int audio);

  /// Takes the last edit back (throws [MatchEditException] when the matches
  /// changed since).
  Future<MatchSnapshot> undo(String bookId, MatchUndo undo);

  /// Discards the manual rows and matches again.
  Future<MatchResult> reset(String bookId);

  /// Fires when the link, the text or the book's rows changed underneath
  /// (a re-match may be due): the screen loads again.
  Stream<void> changes(String bookId);
}

/// The real port over the composition of this scope.
final class ServiceChapterMatchReviewPort implements ChapterMatchReviewPort {
  /// Creates the port.
  const ServiceChapterMatchReviewPort(this._composition, this._repository);

  final Future<CompanionTextComposition> _composition;
  final Future<LibraryRepository> _repository;

  Future<ChapterMatcher> get _matcher async =>
      (await _composition).chapterMatcher;

  @override
  Future<ChapterReviewHeader> header(String bookId) async {
    final details = await (await _repository).getBook(bookId);
    String? textTitle;
    try {
      final state = await (await _composition).cardPort.watch(bookId).first;
      if (state is CardLinked) textTitle = state.text.title;
    } on Object {
      textTitle = null;
    }
    return ChapterReviewHeader(
      bookTitle: details?.book.title ?? '',
      textTitle: textTitle,
    );
  }

  @override
  Future<MatchResult> load(String bookId) async =>
      (await _matcher).ensure(bookId);

  @override
  Future<MatchEdit> setTextChapter(String bookId, int audio, int text) async =>
      (await _matcher).setTextChapter(bookId, audio, text);

  @override
  Future<MatchEdit> setNoMatch(String bookId, int audio) async =>
      (await _matcher).setNoMatch(bookId, audio);

  @override
  Future<MatchSnapshot> undo(String bookId, MatchUndo undo) async =>
      (await _matcher).undo(bookId, undo);

  @override
  Future<MatchResult> reset(String bookId) async =>
      (await _matcher).resetToAutomatic(bookId);

  @override
  Stream<void> changes(String bookId) async* {
    yield* (await _composition).changes;
  }
}

/// The screen's port: the matcher of the companion text composition.
final chapterMatchReviewPortProvider = Provider<ChapterMatchReviewPort>(
  (ref) => ServiceChapterMatchReviewPort(
    ref.watch(companionTextCompositionProvider.future),
    ref.watch(libraryRepositoryProvider.future),
  ),
);
