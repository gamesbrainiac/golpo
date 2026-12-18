import 'package:golpo_core/golpo_core.dart';

import 'incoming_files.dart';

/// What [resolveIncoming] made of the files other apps handed over.
final class IncomingBatch {
  const IncomingBatch({
    required this.sources,
    required this.unsupported,
    this.paths = const [],
  });

  /// Audio files that arrived as plain files (iOS open-in: the system's copy
  /// in the app's Inbox), to be imported by path; the caller deletes them.
  final List<String> paths;

  /// The audio files to copy once into Golpo's storage, in the order they
  /// arrived (`LinkedSource.copyOnce`, never linked).
  final List<LinkedSource> sources;

  /// Display names of the files that are not audio the importer supports, or
  /// that could not be read at all.
  final List<String> unsupported;
}

/// File extensions for the audio types a sender may declare when the display
/// name carries none (a provider that hides the extension).
const _extensionByMime = {
  'audio/mpeg': 'mp3',
  'audio/mp3': 'mp3',
  'audio/mp4': 'm4a',
  'audio/x-m4a': 'm4a',
  'audio/m4a': 'm4a',
  'audio/x-m4b': 'm4b',
  'audio/m4b': 'm4b',
  'audio/aac': 'aac',
  'audio/aacp': 'aac',
  'audio/flac': 'flac',
  'audio/x-flac': 'flac',
  'audio/wav': 'wav',
  'audio/x-wav': 'wav',
  'audio/wave': 'wav',
  'audio/opus': 'opus',
  'audio/ogg': 'opus',
};

/// The name to import [displayName] under, or null when it is not a
/// supported audio file: a supported extension wins; otherwise the declared
/// [mimeType] names the extension to add.
String? importNameFor(String displayName, String? mimeType) {
  if (displayName.contains('.') &&
      AudioFormat.fromExtension(displayName) != null) {
    return displayName;
  }
  final extension = _extensionByMime[mimeType?.toLowerCase().split(';').first];
  if (extension == null || displayName.isEmpty) return null;
  return '$displayName.$extension';
}

/// Looks each of [files] up (name, size) through [access] and sorts them:
/// supported audio becomes a copy-once source, anything else is named in
/// [IncomingBatch.unsupported]. Reads no file content: that happens in the
/// import, from the shared URI's descriptor, in chunks.
Future<IncomingBatch> resolveIncoming(
  List<IncomingFile> files,
  DocumentAccess access,
) async {
  final sources = <LinkedSource>[];
  final unsupported = <String>[];
  final paths = <String>[];
  for (final file in files) {
    if (file.uri.startsWith('file:')) {
      final path = Uri.parse(file.uri).toFilePath();
      final name = path.substring(path.lastIndexOf('/') + 1);
      if (importNameFor(name, file.mimeType) == name) {
        paths.add(path);
      } else {
        unsupported.add(name);
      }
      continue;
    }
    final DocumentStat stat;
    try {
      stat = (await access.stat([file.uri])).single;
    } on DocumentException {
      unsupported.add(_lastSegment(file.uri));
      continue;
    }
    final shown = stat.displayName;
    final name = shown == null || shown.isEmpty
        ? _lastSegment(file.uri)
        : shown;
    if (stat.error != null) {
      unsupported.add(name);
      continue;
    }
    final importName = importNameFor(name, stat.mimeType ?? file.mimeType);
    if (importName == null) {
      unsupported.add(name);
      continue;
    }
    sources.add(
      LinkedSource(
        documentUri: file.uri,
        displayName: importName,
        grantUri: file.uri,
        sizeBytes: stat.sizeBytes,
        modifiedAtMs: stat.lastModifiedMs,
        copyOnce: true,
      ),
    );
  }
  return IncomingBatch(
    sources: sources,
    unsupported: unsupported,
    paths: paths,
  );
}

String _lastSegment(String uri) {
  final segments = Uri.parse(uri).pathSegments;
  return segments.isEmpty ? uri : Uri.decodeComponent(segments.last);
}
