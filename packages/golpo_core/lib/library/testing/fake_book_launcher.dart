import '../book_launcher.dart';

/// One kind of call a [FakeBookLauncher] received.
enum BookLauncherCallKind { open, resume, unload }

/// A [BookLauncher] for tests that records its calls.
final class FakeBookLauncher implements BookLauncher {
  /// The calls so far, in order, as `(kind, book id)`.
  final List<(BookLauncherCallKind, String)> calls = [];

  /// What [open] and [resume] answer with, per book id; [defaultResult]
  /// otherwise.
  final Map<String, BookLaunchResult> results = {};

  /// The answer for a book without an entry in [results].
  BookLaunchResult defaultResult = BookLaunchResult.opened;

  /// Ids passed to [open], in order.
  List<String> get opened => _ids(BookLauncherCallKind.open);

  /// Ids passed to [resume], in order.
  List<String> get resumed => _ids(BookLauncherCallKind.resume);

  /// Ids passed to [unload], in order.
  List<String> get unloaded => _ids(BookLauncherCallKind.unload);

  List<String> _ids(BookLauncherCallKind kind) => [
    for (final (k, id) in calls)
      if (k == kind) id,
  ];

  @override
  Future<BookLaunchResult> open(String bookId) async {
    calls.add((BookLauncherCallKind.open, bookId));
    return results[bookId] ?? defaultResult;
  }

  @override
  Future<BookLaunchResult> resume(String bookId) async {
    calls.add((BookLauncherCallKind.resume, bookId));
    return results[bookId] ?? defaultResult;
  }

  @override
  Future<void> unload(String bookId) async {
    calls.add((BookLauncherCallKind.unload, bookId));
  }
}
