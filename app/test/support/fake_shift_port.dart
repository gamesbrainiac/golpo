// A fake of the suggested-correction port (task 3.31) over a
// [FakeReviewPort]: applying it is that port's own edit, as in the app.
import 'dart:async';

import 'package:golpo/features/companion_text/shift/shift_suggestion.dart';
import 'package:golpo_core/golpo_core.dart';

import 'fake_chapter_review_port.dart';

final class FakeShiftPort implements ShiftSuggestionPort {
  FakeShiftPort(this.review, {this.suggested});

  final FakeReviewPort review;

  /// What the lengths suggest while no match is the user's.
  ShiftSuggestion? suggested;
  bool dismissed = false;

  /// Makes the next answer throw this.
  Object? error;

  @override
  Future<ShiftSuggestion?> suggestion(String bookId) async =>
      dismissed || review.rows.any((r) => r.manual) ? null : suggested;

  void _fail() {
    final e = error;
    error = null;
    if (e != null) throw e;
  }

  @override
  Future<MatchEdit> apply(String bookId, ShiftSuggestion suggestion) async {
    _fail();
    if (!suggestion.fits(review.snapshot.stored)) {
      throw const MatchEditException(MatchEditProblem.suggestionExpired);
    }
    return review.setTextChapter(bookId, suggestion.audio, suggestion.text);
  }

  @override
  Future<void> dismiss(String bookId) async {
    _fail();
    dismissed = true;
  }
}

/// Twelve audio chapters that count on over a text with a chapter 5.5, and
/// the correction from audio chapter 6.
FakeShiftPort shiftedBook() {
  final audio = numberedTitles(12);
  final text = numberedTitles(11)..insert(5, 'Chapter 5.5');
  return FakeShiftPort(
    FakeReviewPort(
      rows: matchRowsOf(alignChapters(audio, text), const {}),
      meta: reviewMeta(audioTitles: audio, textTitles: text),
    ),
    suggested: const ShiftSuggestion(audio: 5, text: 5, fingerprint: 'fp'),
  );
}
