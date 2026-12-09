/// Fallbacks for tags the reader did not find.
library;

import 'metadata_reader.dart';

/// The file name without its directory and last extension: `/x/story.mp3`
/// gives `story`. Both `/` and `\` separate directories. A name that is only
/// an extension (`.mp3`) is returned as is.
String titleFromFileName(String path) {
  final slash = path.lastIndexOf(RegExp(r'[/\\]'));
  final name = slash < 0 ? path : path.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

/// The book title for [path]: the title tag, or the file name without
/// extension when the tag is absent.
String bookTitleFor(String path, AudioMetadata metadata) =>
    metadata.title ?? titleFromFileName(path);
