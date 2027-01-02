/// Where the words heard of unfinished maps lie (follow-the-audio design D4).
library;

import 'dart:typed_data';

/// Directory under the storage root for the files of [HeardWordFiles]. The
/// device's own backups must leave it out: words heard are content of a book.
const String heardWordsDirectoryName = 'HeardWords';

/// The files of one directory that holds nothing else. Their names are random
/// (see `DriftAudioTextMapStore`) and say nothing about a book.
///
/// The `dart:io` implementation is `IoHeardWordFiles` in
/// `package:golpo_core/library_import_io.dart`.
abstract interface class HeardWordFiles {
  /// The size of [name] in bytes, or null when there is no such file.
  Future<int?> length(String name);

  /// All of [name], or null when there is no such file.
  Future<Uint8List?> read(String name);

  /// Cuts [name] off after its first [at] bytes, adds [bytes] there and returns
  /// when the device has them for good. Makes the file when [at] is 0.
  Future<void> write(String name, int at, Uint8List bytes);

  /// Deletes [name]. Nothing there is not an error.
  Future<void> delete(String name);

  /// The names of all files; none when the directory is not there.
  Future<List<String>> names();
}
