/// The single-range subset of HTTP range requests (RFC 9110 section 14) that
/// the Cast file server supports (add-playback task 7.10).
library;

import 'cast_serving_limits.dart';

/// What to send for a request's `Range` header.
sealed class RangeDecision {
  const RangeDecision();

  /// Decides how to answer a `Range` header value [header] (null when absent)
  /// for a body of [length] bytes. [ifRange] is the `If-Range` header value.
  ///
  /// - No header, a unit other than `bytes`, or any `If-Range` (the server
  ///   sends no validators, so none can match): [FullBody] (200).
  /// - One satisfiable range: [PartialBody] (206), with the end clamped to
  ///   the last byte.
  /// - A range that starts at or past the end, a suffix of zero bytes, a
  ///   malformed `bytes` value, more than one range, or an oversized header:
  ///   [Unsatisfiable] (416). RFC 9110 allows rejecting invalid and
  ///   multi-range requests; receivers only ever ask for one range, and
  ///   rejecting them avoids multipart bodies altogether.
  static RangeDecision of(String? header, int length, {String? ifRange}) {
    if (header == null || ifRange != null) return const FullBody();
    if (header.length > CastServingLimits.maxRangeHeaderLength) {
      return const Unsatisfiable();
    }
    final eq = header.indexOf('=');
    if (eq < 0) return const Unsatisfiable();
    final unit = header.substring(0, eq).trim().toLowerCase();
    if (unit != 'bytes') return const FullBody();
    final spec = header.substring(eq + 1).trim();
    if (spec.contains(',')) return const Unsatisfiable();
    final match = _spec.firstMatch(spec);
    if (match == null) return const Unsatisfiable();
    final first = match.group(1)!;
    final last = match.group(2)!;
    if (first.isEmpty) {
      // Suffix range: the final `last` bytes.
      if (last.isEmpty) return const Unsatisfiable();
      final suffix = int.parse(last);
      if (suffix == 0 || length == 0) return const Unsatisfiable();
      final start = suffix >= length ? 0 : length - suffix;
      return PartialBody(start, length - 1);
    }
    final start = int.parse(first);
    if (start >= length) return const Unsatisfiable();
    if (last.isEmpty) return PartialBody(start, length - 1);
    final end = int.parse(last);
    if (end < start) return const Unsatisfiable();
    return PartialBody(start, end >= length ? length - 1 : end);
  }

  // Digits are capped so int.parse never overflows; a longer number is
  // malformed (and far beyond any file).
  static final _spec = RegExp('^([0-9]{0,$_digits})-([0-9]{0,$_digits})\$');
  static const _digits = CastServingLimits.maxRangeDigits;
}

/// Send the whole body with status 200.
final class FullBody extends RangeDecision {
  /// The decision to send everything.
  const FullBody();
}

/// Send bytes [start] to [end] (both inclusive) with status 206.
final class PartialBody extends RangeDecision {
  /// The decision to send `start..end`.
  const PartialBody(this.start, this.end);

  /// The first byte sent.
  final int start;

  /// The last byte sent (inclusive).
  final int end;

  /// The number of bytes sent.
  int get count => end - start + 1;

  /// The `Content-Range` value for a body of [length] bytes.
  String contentRange(int length) => 'bytes $start-$end/$length';

  @override
  bool operator ==(Object other) =>
      other is PartialBody && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'PartialBody($start-$end)';
}

/// Send status 416 with `Content-Range: bytes */<length>`.
final class Unsatisfiable extends RangeDecision {
  /// The decision to refuse the range.
  const Unsatisfiable();

  /// The `Content-Range` value for a body of [length] bytes.
  static String contentRange(int length) => 'bytes */$length';
}
