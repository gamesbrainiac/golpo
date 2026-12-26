/// Fuzz test of the plugin package archive reader and the manifest reader
/// (add-plugin-runtime task 1.10; both read untrusted files).
///
/// Excluded from the normal run and from `make check`: `tools/test.sh` passes
/// `-x fuzz`. Run it with
///
///     cd packages/golpo_plugin_host
///     fvm dart test test/fuzz/package_fuzz_test.dart --tags fuzz
///
/// (10,000 cases, seeds 1 to 10000), or for a time budget with fresh seeds
/// from the repository root: `make fuzz [FUZZ_MINUTES=15]`. A failing case
/// prints its seed; `FUZZ_SEED=<n>` replays exactly that case, and its input
/// is saved under `build/fuzz/` (never committed). The environment variables
/// are described in `fuzz_support.dart`.
///
/// For every case: the reader accepts or raises `PackageException` (the
/// manifest reader returns `ManifestRejected`); anything else escaping, a case
/// over 5 seconds, resident memory over 3 GiB (it was about 1.2 GiB after 40,000 cases and 2 GiB after 136,000), a write
/// outside the staging base, or an accepted package that breaks a documented
/// limit (checked without the parser's own code, `independent_checks.dart`)
/// fails the run. Cases built from a mutation that certainly breaks a
/// documented rule must be refused, and benign mutations must be accepted.
@Tags(['fuzz'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';
import 'fuzz_support.dart';
import 'independent_checks.dart';
import 'package_mutators.dart';

const _name = 'package';

void main() {
  final config = FuzzConfig.fromEnvironment();
  late Directory parent;
  late Directory base;
  late Directory inbox;
  late List<BasePackage> pool;
  late List<Uint8List> rawPool;
  late Map<String, int> before;

  setUpAll(() async {
    parent = Directory.systemTemp.createTempSync('package_fuzz_');
    base = Directory('${parent.path}/base')..createSync();
    inbox = Directory('${parent.path}/in')..createSync();
    File('${parent.path}/sentinel.txt').writeAsStringSync('keep');
    final loaded = await _loadPool();
    pool = loaded.$1;
    rawPool = loaded.$2;
    expect(pool, isNotEmpty);
    before = _snapshot(parent);
  });
  tearDownAll(() {
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });

  test(
    'the package and manifest readers accept or refuse every mutated input',
    () async {
      final cwdBefore = _listing(Directory.current);
      final oracle = <Cert, int>{for (final c in Cert.values) c: 0};
      var archiveCases = 0;
      var manifestCases = 0;

      Future<void> runCase(int seed, FuzzRecorder rec) async {
        final r = Rng(seed);
        if (r.chance(0.65)) {
          archiveCases++;
          final c = _archiveCase(r, pool, rawPool, rec);
          oracle.update(c.cert, (n) => n + 1);
          await _checkArchive(c, rec, base, parent, inbox, before, r);
        } else {
          manifestCases++;
          final c = _manifestCase(r, pool, rec);
          oracle.update(c.cert, (n) => n + 1);
          _checkManifest(c, rec);
        }
      }

      final budget = config.budget;
      final result = await runFuzz(
        name: _name,
        config: config,
        runCase: runCase,
      );
      final accepted = result.outcomes.entries
          .where((e) => e.key.endsWith(' accepted'))
          .fold(0, (s, e) => s + e.value);
      // ignore: avoid_print
      print(
        'archive cases $archiveCases, manifest cases $manifestCases; '
        'accepted $accepted of ${result.cases} '
        '(${(100 * accepted / max(1, result.cases)).toStringAsFixed(1)}%); '
        'oracle: refuse-certain ${oracle[Cert.reject]}, '
        'accept-certain ${oracle[Cert.accept]}, '
        'unknown ${oracle[Cert.unknown]}',
      );
      expect(
        _listing(Directory.current),
        cwdBefore,
        reason: 'a case wrote into the working directory',
      );
      expect(
        result.failures.map((f) => 'seed ${f.seed}: ${f.message}'),
        isEmpty,
        reason: 'replay one case with FUZZ_SEED=<seed>',
      );
      expect(budget == null || result.cases > 0, isTrue);
    },
    timeout: Timeout(
      (config.budget ?? const Duration(minutes: 40)) +
          const Duration(minutes: 10),
    ),
  );
}

// ------------------------------------------------------------------- cases

class _Case {
  _Case(this.bytes, this.cert, this.kinds);
  final Uint8List bytes;
  final Cert cert;
  final List<String> kinds;
}

_Case _archiveCase(
  Rng r,
  List<BasePackage> pool,
  List<Uint8List> rawPool,
  FuzzRecorder rec,
) {
  final base = pool[r.n(pool.length)];
  final mode = r.weighted([5, 6, 38, 16, 17, 10, 3, 3]);
  final kinds = <String>[];
  Uint8List bytes;
  Cert cert;

  Cert applyStructural(Build b, int count) {
    final names = structuralMutators.keys.toList();
    final weights = [for (final n in names) structuralMutators[n]!.$1];
    final certs = <Cert>[];
    for (var i = 0; i < count; i++) {
      final name = names[r.weighted(weights)];
      final c = structuralMutators[name]!.$2(b, r);
      certs.add(c);
      kinds.add(c == Cert.noop ? '$name$noopNote' : name);
    }
    return combine(certs);
  }

  (Uint8List, Cert) applyBytes(Uint8List a, bool valid, int count) {
    final names = byteMutators.keys.toList();
    final weights = [for (final n in names) byteMutators[n]!.$1];
    var current = a;
    var stillValid = valid;
    final certs = <Cert>[];
    for (var i = 0; i < count; i++) {
      final name = names[r.weighted(weights)];
      final other = pool[r.n(pool.length)].archive;
      final m = byteMutators[name]!.$2(current, stillValid, r, other);
      current = m.bytes;
      stillValid = false;
      certs.add(m.cert);
      kinds.add(name);
    }
    return (current, combine(certs));
  }

  switch (mode) {
    case 0:
      kinds.add('untouched');
      bytes = base.build().toBytes();
      cert = Cert.accept;
    case 1:
      final b = base.build();
      final pick = r.pick(['stored-method', 'pretty-manifest', 'bundle-text']);
      kinds.add(pick);
      cert = _sizeAware(b, structuralMutators[pick]!.$2(b, r));
      bytes = b.toBytes();
    case 2:
      final b = base.build();
      cert = applyStructural(b, 1);
      cert = _sizeAware(b, cert);
      bytes = b.toBytes();
    case 3:
      final b = base.build();
      cert = _sizeAware(b, applyStructural(b, r.range(2, 3)));
      bytes = b.toBytes();
    case 4:
      // Byte-level mutation of the original file or a rebuilt one.
      (bytes, cert) = applyBytes(base.archive, true, r.pick([1, 1, 1, 2, 3]));
    case 5:
      // A mutated manifest inside an otherwise valid archive.
      final b = base.build();
      final m = mutateManifest(base.manifest, r);
      b.role('manifest')!
        ..data = m.bytes
        ..compressedData = null
        ..crc = null;
      kinds.addAll(m.kinds.map((k) => 'in-zip $k'));
      bytes = b.toBytes();
      cert = _sizeAware(b, m.cert);
    case 6:
      kinds.add('garbage');
      bytes = garbage(r);
      cert = Cert.reject;
    default:
      kinds.add('corpus-bytes');
      final raw = rawPool[r.n(rawPool.length)];
      (bytes, _) = applyBytes(raw, false, r.range(1, 3));
      cert = Cert.unknown;
  }
  rec
    ..input = bytes
    ..kind =
        'archive: ${kinds.length == 1 ? kinds.first : 'combination of ${kinds.length}'}'
    ..notes = '${base.label}; ${kinds.join(' + ')}; oracle ${cert.name}';
  return _Case(bytes, cert, kinds);
}

/// A mutation that is benign in itself still makes a package too large when
/// the base was close to a limit.
Cert _sizeAware(Build b, Cert cert) {
  if (cert != Cert.accept) return cert;
  final manifest = b.role('manifest');
  if (b.dataTotal > maxPackageBytes ||
      (manifest != null && manifest.data.length > 256 * 1024)) {
    return Cert.reject;
  }
  return cert;
}

_Case _manifestCase(Rng r, List<BasePackage> pool, FuzzRecorder rec) {
  final valid = pool.where((p) => p.manifestFullyValid).toList();
  final base = valid[r.n(valid.length)];
  final bool untouched = r.chance(0.04);
  final Uint8List bytes;
  final Cert cert;
  final List<String> kinds;
  if (untouched) {
    bytes = Uint8List.fromList(_encode(base.manifest));
    cert = Cert.accept;
    kinds = ['untouched'];
  } else {
    final m = mutateManifest(base.manifest, r);
    bytes = m.bytes;
    cert = m.cert;
    kinds = m.kinds;
  }
  rec
    ..input = bytes
    ..kind =
        'manifest: ${kinds.length == 1 ? kinds.first : 'combination of ${kinds.length}'}'
    ..notes = '${base.label}; ${kinds.join(' + ')}; oracle ${cert.name}';
  return _Case(bytes, cert, kinds);
}

List<int> _encode(Map<String, Object?> manifest) =>
    utf8.encode(jsonEncode(manifest));

// ------------------------------------------------------------------ checks

Future<void> _checkArchive(
  _Case c,
  FuzzRecorder rec,
  Directory base,
  Directory parent,
  Directory inbox,
  Map<String, int> before,
  Rng r,
) async {
  final written = <(String, int)>[];
  final reader = ArchiveReader(
    stagingBase: base,
    onWrite: (n, b) => written.add((n, b)),
  );
  StagedPackage? staged;
  PackageException? refused;
  try {
    final entry = r.weighted([80, 10, 10]);
    if (entry == 0) {
      staged = await reader.readBytes(c.bytes);
    } else if (entry == 1) {
      final f = File('${inbox.path}/case.golpo')..writeAsBytesSync(c.bytes);
      try {
        staged = await reader.readFile(f);
      } finally {
        f.deleteSync();
      }
    } else {
      final chunk = r.range(1, 70000);
      staged = await reader.readStream(
        Stream.fromIterable([
          for (var i = 0; i < c.bytes.length; i += chunk)
            c.bytes.sublist(i, min(c.bytes.length, i + chunk)),
        ]),
      );
    }
  } on PackageException catch (e) {
    refused = e;
  }

  if (refused != null) {
    rec.outcome = 'archive refused ${refused.error.code.code}';
    if (refused.errors.isEmpty) {
      throw FuzzFailure('PackageException without errors');
    }
    if (base.listSync().isNotEmpty) {
      throw FuzzFailure('staging was not removed after a refusal');
    }
    if (written.isNotEmpty && base.listSync().isNotEmpty) {
      throw FuzzFailure('a refused package left files');
    }
    if (c.cert == Cert.accept) {
      throw FuzzFailure(
        'a valid package (${c.kinds.join(' + ')}) was refused: '
        '${refused.errors.join(', ')}',
      );
    }
  } else {
    rec.outcome = 'archive accepted';
    final problems = acceptedPackageProblems(staged!, c.bytes, base);
    for (final f in staged.files) {
      final file = File(f.path);
      if (!file.existsSync() || file.lengthSync() != f.size) {
        problems.add('${f.name} on disk is not ${f.size} bytes');
      } else if (sha256Hex(file.readAsBytesSync()) != f.sha256) {
        problems.add('${f.name} on disk does not match its recorded sha256');
      }
    }
    final onDisk = staged.directory.listSync().map((e) => e.path).toSet();
    if (onDisk.length != staged.files.length ||
        !staged.files.every((f) => onDisk.contains(f.path))) {
      problems.add('the staging directory holds other files than staged');
    }
    final bytesWritten = written.fold(0, (s, w) => s + w.$2);
    if (bytesWritten != staged.files.fold<int>(0, (s, f) => s + f.size)) {
      problems.add(
        'wrote $bytesWritten bytes, staged files add up differently',
      );
    }
    // The manifest reader must also answer in its own documented type.
    readManifestBytes(
      staged.manifestBytes,
      validators: defaultManifestValidators,
    );
    await staged.discard();
    if (base.listSync().isNotEmpty) problems.add('discard left files behind');
    if (problems.isNotEmpty) {
      throw FuzzFailure(
        'accepted a package that breaks limits: ${problems.join('; ')}',
      );
    }
    if (c.cert == Cert.reject) {
      throw FuzzFailure(
        'accepted a package that breaks a documented rule '
        '(${c.kinds.join(' + ')})',
      );
    }
  }
  final after = _snapshot(parent);
  if (!_same(before, after)) {
    throw FuzzFailure('files changed outside the staging base: $after');
  }
  if (File('${parent.path}/sentinel.txt').readAsStringSync() != 'keep') {
    throw FuzzFailure('the sentinel file changed');
  }
}

void _checkManifest(_Case c, FuzzRecorder rec) {
  final ManifestParseResult result = readManifestBytes(
    c.bytes,
    validators: defaultManifestValidators,
  );
  switch (result) {
    case ManifestParsed(:final manifest):
      rec.outcome = 'manifest accepted';
      final problems = <String>[];
      final strict = strictJsonProblem(c.bytes);
      if (strict != null) problems.add('not strict JSON: $strict');
      problems.addAll(acceptedManifestProblems(manifest));
      canonicalJson(manifest.toJson());
      if (problems.isNotEmpty) {
        throw FuzzFailure(
          'accepted a manifest that breaks limits: ${problems.join('; ')}',
        );
      }
      if (c.cert == Cert.reject) {
        throw FuzzFailure(
          'accepted a manifest that breaks a documented rule (${c.kinds.join(' + ')})',
        );
      }
    case ManifestRejected(:final errors):
      rec.outcome = 'manifest refused ${errors.first.code.code}';
      if (errors.isEmpty) throw FuzzFailure('ManifestRejected without errors');
      if (c.cert == Cert.accept) {
        throw FuzzFailure(
          'a valid manifest (${c.kinds.join(' + ')}) was refused: '
          '${errors.join(', ')}',
        );
      }
  }
}

// -------------------------------------------------------------------- pool

Future<(List<BasePackage>, List<Uint8List>)> _loadPool() async {
  final tmp = Directory.systemTemp.createTempSync('package_fuzz_pool_');
  final reader = ArchiveReader(stagingBase: tmp);
  final pool = <BasePackage>[];
  final raw = <Uint8List>[];

  Future<void> add(String label, Uint8List archive) async {
    final StagedPackage staged;
    try {
      staged = await reader.readBytes(archive);
    } on PackageException {
      raw.add(archive);
      return;
    }
    final entries = <E>[];
    for (final f in staged.files) {
      final e = E(f.role.name, f.name, File(f.path).readAsBytesSync());
      entries.add(e);
    }
    final manifest =
        jsonDecode(utf8.decode(staged.manifestBytes)) as Map<String, Object?>;
    final fully = readManifestBytes(
      staged.manifestBytes,
      validators: defaultManifestValidators,
    ).isValid;
    await staged.discard();
    final built = Build(entries).toBytes();
    pool.add(
      BasePackage(label, entries, built, manifest, manifestFullyValid: fully),
    );
    raw.add(archive);
  }

  for (final dir in [
    '../../app/assets/plugins',
    'test/fixtures/packages/good',
    'test/fixtures/packages/corpus',
  ]) {
    final d = Directory(dir);
    if (!d.existsSync()) continue;
    final files =
        d
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.golpo'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      await add(f.path.split('/').last, f.readAsBytesSync());
    }
  }
  // Small synthetic packages: with and without icon and signature, stored and
  // deflated, so that the shape of the pool does not depend on the files above.
  final r = Rng(7);
  for (final (icon, sig, method) in [
    (false, false, 0),
    (true, false, 8),
    (false, true, 8),
    (true, true, 0),
    (true, true, 8),
  ]) {
    final bundle = '// ${r.text(200)}\nglobalThis.plugin = {};\n'.codeUnits;
    await add(
      'synthetic-${icon ? 'icon' : 'noicon'}-${sig ? 'sig' : 'nosig'}-m$method',
      buildZip(
        packageEntries(
          withIcon: icon,
          withSignature: sig,
          method: method,
          bundle: bundle,
        ),
      ),
    );
  }
  tmp.deleteSync(recursive: true);
  return (pool, raw);
}

Map<String, int> _snapshot(Directory parent) => {
  for (final e in snapshot(parent).entries)
    if (!e.key.startsWith('/in')) e.key: e.value,
};

bool _same(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

Set<String> _listing(Directory d) => {
  for (final e in d.listSync(followLinks: false))
    if (!e.path.contains('/build') && !e.path.contains('.dart_tool')) e.path,
};
