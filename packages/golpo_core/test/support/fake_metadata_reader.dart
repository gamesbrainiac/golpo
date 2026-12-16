import 'package:golpo_core/golpo_core.dart';

/// A [MetadataReader] that answers from a fixed table keyed by path.
///
/// Each value is either an [AudioMetadata] (returned) or a
/// [MetadataReadException] (thrown). Any other path throws
/// [MetadataReadErrorKind.fileNotFound]. Every requested path is recorded in
/// [requestedPaths], including the ones that fail.
///
/// With [byFileName] the keys are base names (`book.mp3`) matched against the
/// last segment of the requested path, for files whose directory is only
/// known at run time (such as an import destination).
final class FakeMetadataReader implements MetadataReader {
  FakeMetadataReader([
    Map<String, Object> results = const {},
    this.byFileName = false,
  ]) : _results = Map.of(results) {
    assert(
      results.values.every(
        (v) => v is AudioMetadata || v is MetadataReadException,
      ),
      'values must be AudioMetadata or MetadataReadException',
    );
  }

  /// Whether keys are file names rather than full paths.
  final bool byFileName;

  final Map<String, Object> _results;
  final List<String> _requested = [];

  /// Paths passed to [read], in call order.
  List<String> get requestedPaths => List.unmodifiable(_requested);

  @override
  Future<AudioMetadata> read(String absolutePath, {AudioFormat? format}) async {
    _requested.add(absolutePath);
    final key = byFileName
        ? absolutePath.substring(absolutePath.lastIndexOf('/') + 1)
        : absolutePath;
    final result = _results[key];
    if (result is AudioMetadata) return result;
    if (result is MetadataReadException) throw result;
    throw MetadataReadException(
      MetadataReadErrorKind.fileNotFound,
      'no fake metadata for $absolutePath',
    );
  }
}
