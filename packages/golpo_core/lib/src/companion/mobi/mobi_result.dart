/// The typed outcomes of the MOBI container reader (add-companion-texts task
/// 2.7, design D5). Every public reader call returns a [MobiResult]; no
/// exception escapes it for any byte sequence.
library;

import '../ingest/sniff.dart' show TextRefusal;

/// Why a MOBI file (or one of its records) could not be read.
enum MobiProblem {
  /// The PalmDB or a header is cut off, an offset or record index points
  /// outside the file, records are out of order or overlap, or a required
  /// header field is missing.
  truncated(TextRefusal.corrupt),

  /// The PalmDB type is neither `BOOKMOBI` nor `TEXtREAd`, or record 0 is
  /// not a MOBI header where one is required.
  notMobi(TextRefusal.corrupt),

  /// The text cannot be decompressed: a bad back-reference, a broken
  /// HUFF/CDIC table, trailing entries longer than the record.
  corrupt(TextRefusal.corrupt),

  /// A non-zero encryption type (DRM; Golpo never decrypts).
  encrypted(TextRefusal.drmProtected),

  /// A compression type other than none (1), PalmDOC (2) or HUFF/CDIC
  /// (17480). Refused at link time.
  unsupportedCompression(TextRefusal.mobiUnsupported),

  /// A text encoding other than Windows-1252 (1252) or UTF-8 (65001).
  unsupportedEncoding(TextRefusal.mobiUnsupported),

  /// A part the converter was asked for is not in the file: the MOBI 6
  /// converter given a KF8-only file, or the KF8 converter a file with no
  /// KF8 part (`convertMobiContent` picks the part, task 2.24).
  unsupportedVariant(TextRefusal.mobiUnsupported),

  /// A record, the text or a dictionary over a reader limit.
  overLimit(TextRefusal.archiveLimits),

  /// The file could not be read.
  unreadable(TextRefusal.unreadable);

  const MobiProblem(this.refusal);

  /// The user-facing refusal.
  final TextRefusal refusal;
}

/// The outcome of a reader call: [MobiOk] or [MobiFailure].
sealed class MobiResult<T> {
  const MobiResult();
}

/// The call succeeded with [value].
final class MobiOk<T> extends MobiResult<T> {
  const MobiOk(this.value);

  final T value;

  @override
  String toString() => 'MobiOk($value)';
}

/// The call was refused.
final class MobiFailure<T> extends MobiResult<T> {
  const MobiFailure(this.problem, this.detail);

  final MobiProblem problem;

  /// English detail for logs; never shown to the user. Starts with
  /// `unexpected:` only when an internal error was caught (a reader bug).
  final String detail;

  /// The user-facing refusal.
  TextRefusal get reason => problem.refusal;

  /// The same failure typed for another value.
  MobiFailure<U> retyped<U>() => MobiFailure<U>(problem, detail);

  @override
  String toString() => 'MobiFailure(${problem.name}: $detail)';
}

/// Internal: thrown inside the reader, turned into a [MobiFailure] at every
/// public boundary.
final class MobiError implements Exception {
  const MobiError(this.problem, this.detail);

  final MobiProblem problem;
  final String detail;

  @override
  String toString() => 'MobiError(${problem.name}: $detail)';
}

/// Throws a [MobiError] of [problem] unless [condition] holds.
void mobiCheck(bool condition, MobiProblem problem, String detail) {
  if (!condition) throw MobiError(problem, detail);
}
