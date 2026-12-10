/// Writes the vector files (`manifest.json`, `allowlist.json`,
/// `package.json`) with the command line
/// `generate_vectors.dart --out DIR --fixtures DIR`. The output is
/// deterministic; see `vectors/README.md`.
library;

import 'dart:io';

import 'package:plugin_fixtures/vectors.dart';

void main(List<String> args) {
  const usage = 'usage: generate_vectors.dart --out <dir> --fixtures <dir>';
  String? out;
  String? fixtures;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--out' && i + 1 < args.length) {
      out = args[++i];
    } else if (args[i] == '--fixtures' && i + 1 < args.length) {
      fixtures = args[++i];
    } else {
      stderr.writeln(usage);
      exit(64);
    }
  }
  if (out == null || fixtures == null) {
    stderr.writeln(usage);
    exit(64);
  }
  final dir = Directory(out)..createSync(recursive: true);
  final files = generateVectors(Directory(fixtures));
  for (final MapEntry(key: name, value: bytes) in files.entries) {
    File('${dir.path}/$name').writeAsBytesSync(bytes);
  }
  stdout.writeln('wrote ${files.length} vector files to ${dir.path}');
}
