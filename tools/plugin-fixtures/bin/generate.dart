/// Writes the plugin fixture set (TEST ONLY keys, good packages and the hostile
/// corpus) into a directory, with the command line `generate.dart --out DIR`.
/// The output is deterministic; see `README.md`.
library;

import 'dart:io';

import 'package:plugin_fixtures/generator.dart';

Future<void> main(List<String> args) async {
  String? out;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out' && i + 1 < args.length) {
      out = args[++i];
    } else if (args[i].startsWith('--out=')) {
      out = args[i].substring('--out='.length);
    } else {
      stderr.writeln('usage: generate.dart --out <dir>');
      exit(64);
    }
  }
  if (out == null) {
    stderr.writeln('usage: generate.dart --out <dir>');
    exit(64);
  }
  final root = Directory(out)..createSync(recursive: true);
  // Remove what an earlier run wrote, so deleted items do not linger. Only
  // the generator's own directories are touched.
  for (final dir in const [
    'keys',
    'good',
    'corpus',
    'sign-in',
    'signature-responses',
  ]) {
    final d = Directory('${root.path}/$dir');
    if (d.existsSync()) d.deleteSync(recursive: true);
  }
  final files = await generateFixtures();
  for (final MapEntry(key: path, value: bytes) in files.entries) {
    final file = File('${root.path}/$path');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }
  stdout.writeln('wrote ${files.length} files to ${root.path}');
}
