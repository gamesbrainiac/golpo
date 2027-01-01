/// The `dart:io` side of `HeardWordFiles`.
library;

import 'dart:io';
import 'dart:typed_data';

import '../heard_word_files.dart';

/// Files in [_directory], which the app keeps out of the device's backups. They
/// get the rights of every file the app makes in its private storage.
final class IoHeardWordFiles implements HeardWordFiles {
  /// The directory is made with the first file. It is never deleted: on iOS
  /// that would lose the mark that keeps it out of the backup.
  const IoHeardWordFiles(this._directory);

  final String _directory;

  File _file(String name) {
    if (name.isEmpty || name.contains(RegExp(r'[^0-9A-Za-z._-]|^\.'))) {
      throw ArgumentError.value(name, 'name');
    }
    return File('$_directory/$name');
  }

  @override
  Future<int?> length(String name) async {
    try {
      return await _file(name).length();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<Uint8List?> read(String name) async {
    try {
      return await _file(name).readAsBytes();
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<void> write(String name, int at, Uint8List bytes) async {
    final file = _file(name);
    if (at == 0) await Directory(_directory).create(recursive: true);
    final out = await file.open(mode: FileMode.writeOnlyAppend);
    try {
      final length = await out.length();
      if (length < at) {
        throw FileSystemException('Shorter than expected', file.path);
      }
      if (length > at) await out.truncate(at);
      await out.setPosition(at);
      await out.writeFrom(bytes);
      await out.flush();
    } finally {
      await out.close();
    }
  }

  @override
  Future<void> delete(String name) async {
    try {
      await File('$_directory/$name').delete();
    } on PathNotFoundException {
      return;
    }
  }

  @override
  Future<List<String>> names() async {
    try {
      return [
        await for (final entry in Directory(
          _directory,
        ).list(followLinks: false))
          if (entry is! Directory) entry.uri.pathSegments.last,
      ];
    } on PathNotFoundException {
      return const [];
    }
  }
}
