/// The storage root and the one place that turns relative paths into
/// absolute ones.
library;

import 'library_repository.dart';
import 'relative_path.dart';

/// Supplies the current absolute storage root directory.
///
/// The app implements this over its documents directory and answers with the
/// path of the running container, which can change after an update; stored
/// data never contains it.
abstract interface class StorageRoot {
  /// The absolute directory path, read afresh on every call.
  String get path;
}

/// A [StorageRoot] with a fixed path, for tests and tools.
final class FixedStorageRoot implements StorageRoot {
  const FixedStorageRoot(this.path);

  @override
  final String path;
}

/// Resolves [RelativePath]s against the current [StorageRoot].
///
/// Purely lexical: it does not touch the file system. See [RelativePath] for
/// the symlink check that belongs to the I/O layer.
final class StorageResolver {
  const StorageResolver(this.root);

  /// Where the root comes from; asked on every call.
  final StorageRoot root;

  static final _absolute = RegExp(r'^(/|[A-Za-z]:[\\/]|\\\\)');

  /// The root without trailing separators, and the separator to use.
  (String, String) _base() {
    final raw = root.path;
    if (!_absolute.hasMatch(raw)) {
      throw LibraryException(
        LibraryErrorKind.invalidPath,
        'The storage root is not an absolute path: $raw',
      );
    }
    final sep = raw.contains(r'\') && !raw.contains('/') ? r'\' : '/';
    var base = raw;
    while (base.length > 1 && (base.endsWith('/') || base.endsWith(r'\'))) {
      base = base.substring(0, base.length - 1);
    }
    return (base == '/' ? '' : base, sep);
  }

  /// The absolute path of [path] under the current root.
  ///
  /// Re-checks that the result is the root followed by the path's segments.
  String resolve(RelativePath path) {
    final (base, sep) = _base();
    final prefix = '$base$sep';
    final result = '$prefix${path.segments.join(sep)}';
    final rest = result.startsWith(prefix)
        ? result.substring(prefix.length)
        : null;
    if (rest == null || RelativePath.tryParse(rest)?.value != path.value) {
      throw LibraryException(
        LibraryErrorKind.invalidPath,
        'The path escapes the storage root: $path',
      );
    }
    return result;
  }

  /// Resolves a stored string, or returns null when it is not a valid
  /// relative path (the caller treats the file as missing).
  String? tryResolveStored(String stored) {
    final path = RelativePath.tryParse(stored);
    return path == null ? null : resolve(path);
  }

  /// The path of [absolute] relative to the current root; throws when it is
  /// outside the root or the root itself.
  RelativePath relativize(String absolute) {
    final (base, sep) = _base();
    final prefix = '$base$sep';
    if (!absolute.startsWith(prefix)) {
      throw LibraryException(
        LibraryErrorKind.invalidPath,
        'The path is outside the storage root: $absolute',
      );
    }
    final rest = absolute.substring(prefix.length);
    if (sep == '/' && rest.contains(r'\')) {
      throw LibraryException(
        LibraryErrorKind.invalidPath,
        'The path contains a backslash: $absolute',
      );
    }
    return RelativePath.parse(rest);
  }
}
