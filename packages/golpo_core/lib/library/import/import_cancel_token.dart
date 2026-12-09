/// Cooperative cancellation for imports.
library;

import 'dart:async';

/// Cancels one import or a whole batch (pass the same token to every import
/// of the batch).
///
/// Cancelling is cooperative: the pipeline checks the token between stages
/// and the copy loop checks it at every chunk boundary, so a running copy
/// stops within one chunk. Once persistence has begun the import is no longer
/// cancellable and completes (or rolls back on its own failure).
final class ImportCancelToken {
  final Completer<void> _cancelled = Completer<void>();

  /// Whether [cancel] has been called.
  bool get isCancelled => _cancelled.isCompleted;

  /// Completes when [cancel] is called.
  Future<void> get whenCancelled => _cancelled.future;

  /// Requests cancellation. Calling it again does nothing.
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}
