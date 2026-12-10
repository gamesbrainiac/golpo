// Checks that the host API 1.0 document names every host member and every
// entry point that the plugin-host-api spec names (task 4.13 of
// add-plugin-runtime).
//
// Run from packages/golpo_plugin_host: `fvm dart run tool/check_api_doc.dart`.
// Exits 0 when the document names them all, 1 when some are missing, and 2
// when a file cannot be read.
//
// A member is named as the text `host.<name>` (for example `host.storage.get`).
// An entry point is named as a code span of its name, `` `name` `` or
// `` `name(...) ``.
import 'dart:io';

const _specPath =
    '../../openspec/changes/add-plugin-runtime/specs/plugin-host-api/spec.md';
const _docPath = 'doc/host-api-v1.md';
const _entryHeading = '### Requirement: Entry points are gated by capability';

Future<void> main() async {
  final root = Platform.script.resolve('../');
  final spec = _read(root.resolve(_specPath));
  final doc = _read(root.resolve(_docPath));

  final members = specMembers(spec);
  final entryPoints = specEntryPoints(spec);
  if (members.isEmpty || entryPoints.isEmpty) {
    stderr.writeln(
      'the spec names no members (${members.length}) or no entry points '
      '(${entryPoints.length}); the check cannot run',
    );
    exitCode = 1;
    return;
  }

  stdout.writeln('spec members: ${members.join(', ')}');
  stdout.writeln('spec entry points: ${entryPoints.join(', ')}');

  final missing = [
    for (final name in members)
      if (!doc.contains('host.$name')) 'host.$name',
    for (final name in entryPoints)
      if (!doc.contains('`$name`') && !doc.contains('`$name('))
        'entry point $name',
  ];
  if (missing.isNotEmpty) {
    stderr.writeln('$_docPath does not name:');
    for (final item in missing) {
      stderr.writeln('  $item');
    }
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'OK: $_docPath names all ${members.length} host members and '
    '${entryPoints.length} entry points',
  );
}

/// Member names the spec writes as `host.<name>`, in order of first use.
Set<String> specMembers(String spec) {
  final pattern = RegExp(
    r'host\.([A-Za-z][A-Za-z0-9]*(?:\.[A-Za-z][A-Za-z0-9]*)?)',
  );
  return {for (final m in pattern.allMatches(spec)) m.group(1)!};
}

/// Entry point names the spec lists in its "Entry points are gated by
/// capability" requirement: the code spans before its first scenario.
Set<String> specEntryPoints(String spec) {
  final start = spec.indexOf(_entryHeading);
  if (start < 0) return {};
  var end = spec.indexOf('\n#### Scenario', start);
  if (end < 0) end = spec.length;
  final body = spec.substring(start + _entryHeading.length, end);
  final token = RegExp(r'`([A-Za-z][A-Za-z0-9]*)`');
  return {for (final m in token.allMatches(body)) m.group(1)!};
}

String _read(Uri uri) {
  try {
    return File.fromUri(uri).readAsStringSync();
  } on FileSystemException catch (e) {
    stderr.writeln('cannot read ${uri.toFilePath()}: ${e.message}');
    exit(2);
  }
}
