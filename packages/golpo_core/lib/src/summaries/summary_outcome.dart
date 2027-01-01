/// What asking for a summary can end with, and what the Recap tab can show
/// (add-book-summaries design D6, D13 and D16). None of it holds book text
/// except the summary itself, and no `toString` shows that.
library;

import 'ai_server_failure.dart';
import 'book_names.dart';
import 'heard_before.dart';
import 'heard_plan.dart';
import 'summary_store.dart';

/// How a request for a summary ended.
sealed class SummaryOutcome {
  const SummaryOutcome();
}

/// What there is to show for a book.
sealed class RecapState {
  const RecapState();
}

/// The summary, new or stored.
final class SummaryReady extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryReady(this.summary);

  /// With the model and the place it reaches, for its label.
  final BookSummary summary;
}

/// There is nothing to summarise, whatever is asked for: a state of the tab
/// and the end of a request.
sealed class SummaryUnavailable implements SummaryOutcome, RecapState {
  const SummaryUnavailable();
}

/// The book has no text that can be read.
final class SummaryNeedsText extends SummaryUnavailable {
  /// Creates the outcome.
  const SummaryNeedsText();
}

/// First the user has to say whether they heard what lies before: ask, give
/// the answer to `HeardBefore.answer`, and ask for the summary again.
final class SummaryAsksHeardBefore extends SummaryUnavailable {
  /// Creates the outcome.
  const SummaryAsksHeardBefore(this.question);

  /// What to ask.
  final HeardBeforeQuestion question;
}

/// Nothing was heard yet, or nothing of the chapter that was asked for.
final class SummaryNothingHeard extends SummaryUnavailable {
  /// Creates the outcome.
  const SummaryNothingHeard(this.leftOut);

  /// Audio chapters that were played and still give no text, and why.
  final Map<int, LeftOutReason> leftOut;
}

/// A chapter of the text could not be read.
final class SummaryTextUnreadable extends SummaryUnavailable {
  /// Creates the outcome.
  const SummaryTextUnreadable();
}

/// The name does not occur in what was heard. Nothing was sent.
final class SummaryNameNotHeard extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryNameNotHeard();
}

/// Too little of the book was heard to tell a story so far. Nothing was sent.
final class SummaryTooLittleHeard extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryTooLittleHeard();
}

/// There is no model to ask: no server is set up, or the user has not agreed
/// to send text to it, or no longer does.
final class SummaryNeedsConsent extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryNeedsConsent();
}

/// The server did not read all of the text, or the context size is too small for
/// it, also in parts. The user is told to raise the context size of the server, or to
/// choose the one it really has in Golpo.
final class SummaryTextCutOff extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryTextCutOff();
}

/// The request to the server failed.
final class SummaryServerFailed extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryServerFailed(this.failure, {this.statusCode});

  /// Why.
  final AiServerFailure failure;

  /// The HTTP status, when the server answered with an error.
  final int? statusCode;
}

/// The library could not read or store a summary.
final class SummaryStorageFailed extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryStorageFailed();
}

/// Something went wrong that has no outcome of its own. The cause is not given,
/// because its text could quote the book.
final class SummaryFailed extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryFailed();
}

/// The user stopped it, or changed the server or removed the text while it ran.
/// Chapter summaries that were finished before are kept, unless the text went.
final class SummaryStopped extends SummaryOutcome {
  /// Creates the outcome.
  const SummaryStopped();
}

/// There is something to summarise.
final class RecapReady extends RecapState {
  /// Creates the state.
  RecapReady({
    required List<HeardSection> chapters,
    required Map<int, LeftOutReason> leftOut,
    required List<BookSummary> summaries,
    List<BookSummary> earlier = const [],
    this.names = const BookNames.none(),
  }) : chapters = List.unmodifiable(chapters),
       leftOut = Map.unmodifiable(leftOut),
       summaries = List.unmodifiable(summaries),
       earlier = List.unmodifiable(earlier);

  /// The chapters heard, in the order of the audiobook.
  final List<HeardSection> chapters;

  /// Audio chapters that were played and give no text, and why.
  final Map<int, LeftOutReason> leftOut;

  /// The stored summaries that are current, the newest first. An outdated one
  /// is not here: it may tell more than was heard.
  final List<BookSummary> summaries;

  /// The stored summaries that lack only what was heard since they were made,
  /// the newest first. They tell nothing that was not heard. One made from
  /// another text or other matches, or from before "Reset progress", is in
  /// neither list.
  final List<BookSummary> earlier;

  /// The people and places of the chapters heard.
  final BookNames names;

  /// The current summary of [subject], or null.
  BookSummary? summaryOf(SummarySubject subject) =>
      summaries.where((s) => s.subject == subject).firstOrNull;
}

/// How far a running job is.
final class SummaryProgress {
  /// Creates it.
  const SummaryProgress({
    required this.done,
    required this.total,
    this.textChapter,
    this._inside = 0,
  });

  /// Finished steps. For the story so far a step is a chapter that had no
  /// summary yet; for a long chapter it is a part.
  final int done;

  /// All steps, with the last one that puts the summary together.
  final int total;

  /// The text chapter being summarised; null for anything else.
  final int? textChapter;

  /// How much of the present step is done.
  final double _inside;

  /// From 0 to 1.
  double get fraction => total == 0 ? 0 : (done + _inside) / total;

  @override
  String toString() => 'SummaryProgress($done of $total)';
}
