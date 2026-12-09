/// A validated path relative to a storage root.
library;

import 'library_repository.dart';

/// A safe relative path: forward slashes only, no `..`, never absolute.
///
/// Rules ([RelativePath.parse] throws [LibraryException] with
/// [LibraryErrorKind.invalidPath] when any is broken):
///
/// - backslashes count as separators and are converted to `/`;
/// - not empty, no empty segment (so no `a//b`, no leading or trailing `/`);
/// - not absolute: no leading `/` (this also covers `\\server\share`), no
///   Windows drive prefix such as `C:`, no leading `~`;
/// - no `..` segment; a `.` segment is dropped (`./a` becomes `a`);
/// - no NUL or other control characters (U+0000 to U+001F, U+007F);
/// - at most [maxLength] characters in total and [maxSegmentLength] per
///   segment.
///
/// Everything else is kept as given, so `%2e%2e` is an ordinary file name.
/// No Unicode normalisation (NFC or NFD) is applied: file systems differ
/// (APFS keeps the bytes it was given, others normalise), and rewriting a
/// name would make the stored path stop matching the file on disk.
///
/// Symlink escapes cannot be seen without I/O. The import tasks must check at
/// the I/O level that a resolved path is not (or does not pass through) a
/// link leaving the storage root, for example by comparing resolved real
/// paths, before reading or writing a file.
final class RelativePath {
  RelativePath._(this.value, this.segments);

  /// Validates and normalises [input], or throws [LibraryException].
  factory RelativePath.parse(String input) {
    final reason = _check(input);
    if (reason != null) {
      throw LibraryException(LibraryErrorKind.invalidPath, reason);
    }
    final segments = [
      for (final s in input.replaceAll(r'\', '/').split('/'))
        if (s != '.') s,
    ];
    return RelativePath._(segments.join('/'), List.unmodifiable(segments));
  }

  /// Longest accepted path in UTF-16 code units.
  static const maxLength = 1024;

  /// Longest accepted segment in UTF-16 code units.
  static const maxSegmentLength = 255;

  /// The normalised path, joined with `/`.
  final String value;

  /// The path split into segments.
  final List<String> segments;

  /// Like [RelativePath.parse], or null when [input] is not acceptable.
  static RelativePath? tryParse(String input) {
    try {
      return RelativePath.parse(input);
    } on LibraryException {
      return null;
    }
  }

  /// This path followed by [child] (itself validated).
  RelativePath join(String child) => RelativePath.parse('$value/$child');

  static final _drive = RegExp(r'^[A-Za-z]:');

  static String? _check(String input) {
    if (input.isEmpty) return 'The path is empty.';
    if (input.length > maxLength) {
      return 'The path is longer than $maxLength characters.';
    }
    for (final unit in input.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) {
        return 'The path contains a control character.';
      }
    }
    final path = input.replaceAll(r'\', '/');
    if (path.startsWith('/')) return 'The path is absolute: $input';
    if (_drive.hasMatch(path)) return 'The path has a drive prefix: $input';
    if (path.startsWith('~')) return 'The path starts with ~: $input';
    var meaningful = 0;
    for (final s in path.split('/')) {
      if (s.isEmpty) return 'The path has an empty segment: $input';
      if (s == '..') return 'The path contains "..": $input';
      if (s.length > maxSegmentLength) {
        return 'A path segment is longer than $maxSegmentLength characters.';
      }
      if (s != '.') meaningful++;
    }
    if (meaningful == 0) return 'The path names nothing: $input';
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is RelativePath && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
