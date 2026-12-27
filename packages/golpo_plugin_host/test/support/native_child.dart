/// Builds a child process that loads the engine library, for tests that need
/// one because the engine may hang or crash in it.
///
/// Not `dart run`: every `dart run` and `dart test` of the workspace copies
/// the native libraries to a temporary folder of its own, writes that
/// folder's path into the one shared `.dart_tool/native_assets.yaml`, and
/// deletes the folder when it ends. A process started meanwhile reads the
/// path of whoever wrote last, so of several simultaneous children all load
/// from one folder, and lose the library ("no such file") when that one ends
/// first (PLG-221). `dart build cli` puts the libraries beside the program
/// and leaves the shared file alone.
library;

import 'dart:io';

import 'package:test/test.dart';

/// Builds [script] (relative to [packageDir]) and answers the program's path.
/// It is deleted after the tests: call this in `setUpAll`.
Future<String> buildNativeChild(Directory packageDir, String script) async {
  final out = Directory.systemTemp.createTempSync('golpo-native-child-');
  addTearDown(() => out.deleteSync(recursive: true));
  final r = await Process.run(Platform.resolvedExecutable, [
    'build',
    'cli',
    '--target',
    script,
    '--output',
    out.path,
  ], workingDirectory: packageDir.path);
  expect(r.exitCode, 0, reason: '$script: ${r.stdout}${r.stderr}');
  final name = script.split('/').last.replaceFirst(RegExp(r'\.dart$'), '');
  return File('${out.path}/bundle/bin/$name').absolute.path;
}
