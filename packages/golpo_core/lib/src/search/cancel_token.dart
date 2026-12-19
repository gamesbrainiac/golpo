/// Cooperative cancellation for one source call.
library;

import 'dart:async';

/// Cancelled at most once; later [cancel] calls do nothing. The gateway maps
/// it to the sandbox's cancellation of the plugin's pending host operations.
final class CancelToken {
  final Completer<void> _completer = Completer<void>();
  bool _cancelled = false;

  /// Whether [cancel] has been called.
  bool get isCancelled => _cancelled;

  /// Completes (without error) once, when the token is cancelled. It never
  /// completes if the token is never cancelled.
  Future<void> get whenCancelled => _completer.future;

  /// Cancels the token. Idempotent.
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    _completer.complete();
  }

  /// Runs [listener] once on cancellation (in a microtask), or soon if the
  /// token is already cancelled.
  void onCancel(void Function() listener) {
    unawaited(_completer.future.then((_) => listener()));
  }
}
