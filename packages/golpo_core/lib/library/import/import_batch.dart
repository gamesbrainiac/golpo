/// Imports many books in a row and summarises the result.
library;

import '../linked/grant_budget.dart';
import 'import_cancel_token.dart';
import 'import_duplicates.dart';
import 'import_models.dart';
import 'import_pipeline.dart';
import 'import_rejection.dart';
import 'import_summary.dart';

/// Progress of the whole batch.
final class ImportBatchProgress {
  const ImportBatchProgress({
    required this.requestIndex,
    required this.requestCount,
    required this.completedBooks,
    required this.current,
  });

  /// Zero-based index of the book being imported.
  final int requestIndex;

  /// Number of books in the batch.
  final int requestCount;

  /// Books finished so far (imported, rejected or skipped).
  final int completedBooks;

  /// The running book's own progress, or null once it has finished.
  final ImportProgress? current;

  /// Fraction of the batch done, from 0 to 1: finished books plus the byte
  /// fraction of the running one.
  double get fraction {
    if (requestCount == 0) return 1;
    final c = current;
    final inner = c == null || c.bytesTotal == 0
        ? 0.0
        : c.bytesCopied / c.bytesTotal;
    return ((completedBooks + inner) / requestCount).clamp(0.0, 1.0);
  }
}

/// Runs [ImportPipeline] over a selection, one book at a time, continuing
/// past rejected books. Cancelling stops the batch; the summary then lists
/// what was imported, rejected and not attempted.
///
/// Build the pipeline with `ImportHooks(validateFile:
/// ImportPreflight(...).check)` so unsupported and corrupt files are
/// rejected before anything is copied.
final class ImportBatch {
  ImportBatch(
    this._pipeline, {
    this.duplicateResolver,
    this.grantLimit,
    this.headroom = grantHeadroom,
  });

  final ImportPipeline _pipeline;

  /// The platform's persisted-grant limit (design L2); when set, linked
  /// single files that would take Golpo past `limit - 16` grants are
  /// rejected with [RejectionReason.grantLimit] and their grant is released.
  final int? grantLimit;

  /// Grants kept free below [grantLimit]; only tests change it.
  final int headroom;

  /// Asked about each duplicate (also: skipped when null and the pipeline has
  /// none, in which case duplicates are imported as new books). A decision
  /// with "apply to all" answers the rest of one [run] without asking again.
  final DuplicateResolver? duplicateResolver;

  /// Imports [requests] in order. A multi-file request is one book: if any
  /// part is rejected the whole book is (the spec forbids a partial book),
  /// with one rejected entry per failing part.
  Future<ImportSummary> run(
    List<ImportRequest> requests, {
    ImportCancelToken? cancelToken,
    void Function(ImportBatchProgress progress)? onProgress,
    DuplicateResolver? duplicateResolver,
  }) async {
    final token = cancelToken ?? ImportCancelToken();
    final base =
        duplicateResolver ??
        this.duplicateResolver ??
        _pipeline.duplicateResolver;
    final resolver = base == null ? null : ApplyToAllResolver(base);
    final imported = <ImportedBookEntry>[];
    final replaced = <ImportedBookEntry>[];
    final rejected = <RejectedFile>[];
    final skipped = <SkippedItem>[];
    final notAttempted = <String>[];
    var cancelled = false;
    final limit = grantLimit;
    final overBudget = limit == null
        ? const <String>{}
        : await _pipeline.grantsOverLimit(requests, limit, headroom: headroom);

    for (var i = 0; i < requests.length; i++) {
      final request = requests[i];
      if (cancelled || token.isCancelled) {
        cancelled = true;
        notAttempted.add(_firstName(request));
        // The picker took a grant for every linked document; one that will
        // not become a book gives it back (design L2).
        await _pipeline.releaseUnusedGrants(request);
        continue;
      }
      if (overBudget.isNotEmpty &&
          request.isLinked &&
          request.linkedSources.every((l) => overBudget.contains(l.grantUri))) {
        rejected.add(
          RejectedFile(
            fileName: _firstName(request),
            reason: RejectionReason.grantLimit,
            requestIndex: i,
          ),
        );
        await _pipeline.releaseUnusedGrants(request);
        continue;
      }
      final task = _pipeline.start(
        request,
        cancelToken: token,
        duplicateResolver: resolver,
      );
      final sub = task.events.listen((event) {
        if (event is ImportProgress) {
          onProgress?.call(
            ImportBatchProgress(
              requestIndex: i,
              requestCount: requests.length,
              completedBooks: i,
              current: event,
            ),
          );
        }
      });
      final ImportOutcome outcome;
      try {
        outcome = await task.outcome;
      } on Object {
        // An unexpected error is one rejected book, not a dead batch.
        rejected.add(
          RejectedFile(
            fileName: _firstName(request),
            reason: RejectionReason.otherError,
            requestIndex: i,
          ),
        );
        continue;
      } finally {
        await sub.cancel();
      }
      switch (outcome) {
        case ImportSucceeded(
          :final book,
          :final keptBothWith,
          :final copiedFromDocuments,
        ):
          imported.add(
            ImportedBookEntry(
              bookId: book.id,
              title: book.title,
              requestIndex: i,
              duplicateOfTitle: keptBothWith?.title,
              copiedFileNames: copiedFromDocuments,
            ),
          );
        case ImportReplaced(:final book):
          replaced.add(
            ImportedBookEntry(
              bookId: book.id,
              title: book.title,
              requestIndex: i,
            ),
          );
        case ImportFailed(:final failures):
          rejected.addAll(_rejections(request, failures, i));
        case ImportSkipped(:final reason, :final duplicateOf):
          skipped.add(
            SkippedItem(
              fileName: _firstName(request),
              reason: reason,
              requestIndex: i,
              existingTitle: duplicateOf?.title,
            ),
          );
        case ImportCancelled():
          cancelled = true;
          notAttempted.add(_firstName(request));
      }
      onProgress?.call(
        ImportBatchProgress(
          requestIndex: i,
          requestCount: requests.length,
          completedBooks: i + 1,
          current: null,
        ),
      );
    }
    return ImportSummary(
      imported: imported,
      replaced: replaced,
      rejected: rejected,
      skipped: skipped,
      notAttempted: notAttempted,
      cancelled: cancelled,
    );
  }

  List<RejectedFile> _rejections(
    ImportRequest request,
    List<ImportFailure> failures,
    int index,
  ) {
    final seen = <String>{};
    final result = <RejectedFile>[];
    for (final failure in failures) {
      final name = failure.sourcePath == null
          ? _firstName(request)
          : request.displayNameOf(failure.sourcePath!);
      // One entry per file; the first failure of a file is its reason.
      if (!seen.add(name)) continue;
      result.add(
        RejectedFile(
          fileName: name,
          reason: RejectionReason.fromFailure(failure),
          requestIndex: index,
        ),
      );
    }
    return result;
  }

  String _firstName(ImportRequest r) => r.firstDisplayName;
}
