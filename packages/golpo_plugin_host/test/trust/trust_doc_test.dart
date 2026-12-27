/// The trust and policy document check (task 5.12 of add-plugin-runtime):
/// `tool/check_trust_doc.dart` passes on the real document, and fails when a
/// D11 policy point or a trust file is missing from a document.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:test/test.dart';

/// The package directory, whether the tests run from it or from the repo root.
final Directory _pkg = () {
  final cwd = Directory.current.absolute;
  final nested = Directory('${cwd.path}/packages/golpo_plugin_host');
  return nested.existsSync() ? nested : cwd;
}();

ProcessResult _run(List<String> args) => Process.runSync(
  Platform.resolvedExecutable,
  ['${_pkg.path}/tool/check_trust_doc.dart', ...args],
  workingDirectory: _pkg.path,
);

void main() {
  late Directory scratch;
  setUp(() => scratch = Directory.systemTemp.createTempSync('trust_doc_'));
  tearDown(() => scratch.deleteSync(recursive: true));

  String realDoc() =>
      File('${_pkg.path}/doc/trust-and-policy.md').readAsStringSync();

  String writeDoc(String text) {
    final f = File('${scratch.path}/doc.md')..writeAsStringSync(text);
    return f.path;
  }

  test('passes on the real document', () {
    final r = _run([]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(r.stdout, contains('OK:'));
  });

  test('names every file in assets/trust', () {
    final doc = realDoc();
    for (final e in Directory(
      '${_pkg.path}/assets/trust',
    ).listSync(recursive: true).whereType<File>()) {
      final rel = e.path.substring('${_pkg.path}/'.length);
      expect(doc, contains(rel));
    }
  });

  test('fails when a D11 policy point is missing', () {
    final doc = realDoc().replaceAll(
      'D11 point `any-source-installs`',
      'a point',
    );
    final r = _run(['--doc', writeDoc(doc)]);
    expect(r.exitCode, 1);
    expect(r.stderr, contains('`any-source-installs`'));
  });

  test('fails when a trust file is not named', () {
    final doc = realDoc().replaceAll('assets/trust/revoked.json', 'the list');
    final r = _run(['--doc', writeDoc(doc)]);
    expect(r.exitCode, 1);
    expect(r.stderr, contains('assets/trust/revoked.json'));
  });

  test('fails when the trust folder holds a file the document lacks', () {
    final dir = Directory('${scratch.path}/trust')..createSync();
    File('${dir.path}/first_party_keys.json').writeAsStringSync('{}');
    File('${dir.path}/extra.json').writeAsStringSync('{}');
    final r = _run(['--trust-dir', dir.path]);
    expect(r.exitCode, 1);
    expect(r.stderr, contains('assets/trust/extra.json'));
  });
}
