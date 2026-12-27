// Checks that the trust and policy document names every file in
// `assets/trust/` and every design D11 policy point (task 5.12 of
// add-plugin-runtime).
//
// Run from packages/golpo_plugin_host:
//   `fvm dart run tool/check_trust_doc.dart [--doc <path>] [--trust-dir <dir>]`
// Exits 0 when the document names them all, 1 when something is missing, and 2
// when a file cannot be read.
//
// A file is named as the text `assets/trust/<path relative to the folder>`.
// A policy point is named as the text "D11 point `<id>`". Each point also
// holds a short quotation from design D11; when the design file is present
// the quotation must still be in it, so the list cannot drift from D11.
import 'dart:io';

const _designPath = '../../openspec/changes/add-plugin-runtime/design.md';
const _defaultDoc = 'doc/trust-and-policy.md';
const _defaultTrustDir = 'assets/trust';
const _docTrustPrefix = 'assets/trust/';

/// The D11 policy points: a stable id and a quotation from design D11.
const policyPoints = <String, String>{
  'apple-guideline-2-5-2':
      'download, install, or execute code which introduces or changes features '
      'or functionality of the app',
  'apple-guideline-4-7': 'certain software that is not embedded in the binary',
  'apple-interpreted-code':
      'Interpreted code may be downloaded to an Application',
  'apple-4-7-conditions':
      'a method for filtering objectionable material, a mechanism to report '
      'content and timely responses to concerns',
  'apple-guideline-5-2-3': 'without explicit authorization from those sources',
  'apple-guideline-3-1-1': 'such as license keys',
  'apple-guideline-2-5-19': 'hidden, dormant, or undocumented features',
  'play-device-network-abuse':
      'This restriction does not apply to code that runs in a virtual machine '
      'or an interpreter where either provides indirect access to Android APIs',
  'play-interpreted-languages':
      'must not allow potential violations of Google Play policies',
  'play-no-self-update':
      "using any method other than Google Play's update mechanism",
  'advertised-purpose':
      'plugins only implement the advertised purpose (finding and downloading '
      'audiobooks and their free companion ebooks) through a fixed host API '
      'that adds no new device capabilities',
  'any-source-installs':
      "Both editions install any plugin at the listener's own risk, after the "
      'unverified warning and the risk tick',
  'offered-plugins-in-binary':
      'The two offered plugins are inside the app package and are reviewed '
      'with it',
  'no-plugin-directory':
      'Nothing in the app lists, advertises or links to plugins by others',
  'any-website':
      'says "Can contact any website" for a plugin that asks for `"*"`, as '
      "Golpo's own LibriVox plugin does",
  'no-money-purchases':
      'Money purchases are not supported at all (credits only)',
  'recheck-before-submission':
      'Rules are re-checked against the current guideline text before each '
      'store submission',
};

Future<void> main(List<String> args) async {
  final root = Platform.script.resolve('../');
  var docArg = _defaultDoc;
  var trustArg = _defaultTrustDir;
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--doc' && i + 1 < args.length) {
      docArg = args[++i];
    } else if (args[i] == '--trust-dir' && i + 1 < args.length) {
      trustArg = args[++i];
    } else {
      stderr.writeln('usage: check_trust_doc.dart [--doc f] [--trust-dir d]');
      exitCode = 2;
      return;
    }
  }
  final doc = _read(root.resolve(docArg));
  final trustDir = Directory.fromUri(root.resolve('$trustArg/'));
  if (!trustDir.existsSync()) {
    stderr.writeln('cannot read ${trustDir.path}: no such folder');
    exitCode = 2;
    return;
  }

  final files = trustFiles(trustDir);
  if (files.isEmpty) {
    stderr.writeln('${trustDir.path} holds no files; the check cannot run');
    exitCode = 1;
    return;
  }

  final problems = <String>[
    for (final f in files)
      if (!doc.contains('$_docTrustPrefix$f'))
        'file $_docTrustPrefix$f is not named',
    for (final id in policyPoints.keys)
      if (!doc.contains('D11 point `$id`')) 'D11 point `$id` is not named',
  ];

  final design = File.fromUri(root.resolve(_designPath));
  if (design.existsSync()) {
    final d11 = _d11Section(design.readAsStringSync());
    final flat = d11.replaceAll(RegExp(r'\s+'), ' ');
    for (final e in policyPoints.entries) {
      if (!flat.contains(e.value)) {
        problems.add(
          'D11 point `${e.key}` quotes text that is no longer in design D11; '
          'update the script',
        );
      }
    }
  }

  stdout.writeln('trust files: ${files.join(', ')}');
  stdout.writeln('D11 points: ${policyPoints.keys.join(', ')}');
  if (problems.isNotEmpty) {
    stderr.writeln('$docArg has problems:');
    for (final p in problems) {
      stderr.writeln('  $p');
    }
    exitCode = 1;
    return;
  }
  stdout.writeln(
    'OK: $docArg names all ${files.length} trust files and '
    '${policyPoints.length} D11 policy points',
  );
}

/// Paths of every file under [dir], relative to it, with `/` separators.
List<String> trustFiles(Directory dir) {
  var base = dir.absolute.path;
  if (base.endsWith('/') || base.endsWith(r'\')) {
    base = base.substring(0, base.length - 1);
  }
  return [
    for (final e in dir.listSync(recursive: true, followLinks: false))
      if (e is File)
        e.absolute.path.substring(base.length + 1).replaceAll(r'\', '/'),
  ]..sort();
}

String _d11Section(String design) {
  final start = design.indexOf('### D11.');
  if (start < 0) return '';
  final end = design.indexOf('\n### D12.', start);
  return design.substring(start, end < 0 ? design.length : end);
}

String _read(Uri uri) {
  try {
    return File.fromUri(uri).readAsStringSync();
  } on FileSystemException catch (e) {
    stderr.writeln('cannot read ${uri.toFilePath()}: ${e.message}');
    exit(2);
  }
}
