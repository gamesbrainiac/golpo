/// Runs [action] over [items] with at most [limit] running at once (task
/// TXT-329). Thousands of small file operations are latency-bound, not
/// bandwidth-bound, so a few in flight finish in a fraction of the time one
/// after another take.
///
/// On the first error nothing new starts, every action already running is
/// waited for (so none is still writing when the caller cleans up), and that
/// first error is rethrown.
Future<void> forEachBounded<T>(
  Iterable<T> items,
  int limit,
  Future<void> Function(T item) action,
) async {
  if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  final iterator = items.iterator;
  Object? error;
  StackTrace? trace;
  Future<void> lane() async {
    while (error == null && iterator.moveNext()) {
      try {
        await action(iterator.current);
      } on Object catch (e, s) {
        error ??= e;
        trace ??= s;
      }
    }
  }

  await Future.wait([for (var i = 0; i < limit; i++) lane()]);
  final failure = error;
  if (failure != null) Error.throwWithStackTrace(failure, trace!);
}
