/// The `dart:io` and `dart:isolate` side of missing-file detection.
///
/// Kept out of `package:golpo_core/golpo_core.dart` so the pure core does not
/// pull in `dart:io`. The app builds `LibraryAvailability` with
/// [IsolateExistenceChecker] for scans and [InProcessExistenceChecker] for
/// single-book checks.
library;

export 'library/availability/io/io_existence_checkers.dart';
