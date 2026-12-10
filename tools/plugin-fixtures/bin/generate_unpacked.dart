/// Writes the unpacked plugin fixture set (task PLG-115: unpacked packages
/// signed with the TEST ONLY keys, and `unpacked.json`) into a directory of
/// its own, with the command line `generate_unpacked.dart --out DIR`. The
/// directory is replaced. The output is deterministic; see `README.md`.
library;

import 'dart:io';

import 'package:plugin_fixtures/generator.dart';

Future<void> main(List<String> args) async {
  const usage = 'usage: generate_unpacked.dart --out <dir>';
  String? out;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out' && i + 1 < args.length) {
      out = args[++i];
    } else if (args[i].startsWith('--out=')) {
      out = args[i].substring('--out='.length);
    } else {
      stderr.writeln(usage);
      exit(64);
    }
  }
  if (out == null) {
    stderr.writeln(usage);
    exit(64);
  }
  final root = Directory(out);
  // The directory holds nothing but this set, so items that were removed
  // from the generator do not linger.
  if (root.existsSync()) root.deleteSync(recursive: true);
  root.createSync(recursive: true);
  final files = await generateUnpackedFixtures();
  for (final MapEntry(key: path, value: bytes) in files.entries) {
    final file = File('${root.path}/$path');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }
  stdout.writeln('wrote ${files.length} files to ${root.path}');
}
