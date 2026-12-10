/// Steps for the unpacked-form scenarios of `features/plugin-package/`
/// (task 1.14 of add-plugin-runtime): a fake web host serves the files and
/// the real [UnpackedSource] stages them into a scratch directory per
/// scenario. The archive steps' "the package proceeds to manifest
/// validation" and "... naming {string}" read the same context keys
/// (`staged`, `errors`, `leftovers`, `scratch`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/package_archive.dart';
import '../support/unpacked_host.dart';
import '../support/zip_builder.dart';

/// Every unpacked phrase this file defines (the stub list of
/// `plugin_package_steps.dart` must not repeat them).
const unpackedStepPhrases = <String>[
  'a manifest at {string} that names the bundle {string}',
  'an unpacked package directory with files:',
  'an unpacked package whose bundle response grows past the 5 MB budget',
  'an unpacked package whose manifest response exceeds 256 KB',
  'nothing is staged',
  'the bundle cannot be found beside it',
  'the files are staged as an archive would be',
  'the host aborts with error {string}',
  'the host fetches nothing from {string}',
  'the host fetches {string}',
  'the host resolves the bundle',
  'the host stages the unpacked package',
];

void registerUnpackedSteps(StepRegistry registry) {
  registry
    ..define(unpackedStepPhrases[0], (ctx, args) {
      final url = Uri.parse(args[0]! as String);
      final name = args[1]! as String;
      final bundle = utf8.encode(bundleSource);
      final host = FakeUnpackedHost()
        ..answers[url] = serveBytes(
          manifestBytes(bundleName: name, bundle: bundle),
        );
      // Whatever the name points to is served, so only the adapter's rule
      // keeps it from being fetched.
      final target = Uri.tryParse(name);
      if (target != null) {
        host.answers[url.resolveUri(target)] = serveBytes(bundle);
      }
      ctx
        ..['manifestUrl'] = url
        ..['bundleUrl'] = target == null ? null : url.resolveUri(target)
        ..['unpackedHost'] = host;
    })
    ..define(unpackedStepPhrases[1], (ctx, args) {
      final names = [for (final row in ctx.table ?? <List<String>>[]) row[0]];
      final bundleName = names.firstWhere(
        (n) => n.endsWith('.js'),
        orElse: () => throw StateError('The table names no .js bundle'),
      );
      final iconName = names.where((n) => n.startsWith('icon.')).firstOrNull;
      final bundle = utf8.encode(bundleSource);
      final files = <String, List<int>>{
        for (final name in names)
          name: switch (name) {
            'manifest.json' => manifestBytes(
              bundleName: bundleName,
              bundle: bundle,
              iconName: iconName,
            ),
            'signature' => signatureBytes,
            _ when name == bundleName => bundle,
            _ when name == iconName => pngIcon,
            _ => utf8.encode('content of $name'),
          },
      };
      ctx
        ..['unpackedFiles'] = files
        ..['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(unpackedStepPhrases[2], (ctx, args) {
      final host = FakeUnpackedHost.beside(_defaultFiles());
      host.answers[host.beside('plugin.js')] = serveEndless();
      ctx['unpackedHost'] = host;
    })
    ..define(unpackedStepPhrases[3], (ctx, args) {
      final files = _defaultFiles();
      final manifest = files['manifest.json']!;
      // The same JSON, padded with whitespace to one byte over 256 KB.
      files['manifest.json'] = Uint8List.fromList([
        manifest.first,
        ...List<int>.filled(maxManifestBytes + 1 - manifest.length, 0x20),
        ...manifest.skip(1),
      ]);
      ctx['unpackedHost'] = FakeUnpackedHost.beside(files);
    })
    ..define(unpackedStepPhrases[4], (ctx, args) {
      // Generic: whichever step staged (or refused) the package recorded
      // what was left in its staging base under `leftovers`.
      final leftovers = ctx['leftovers'];
      if (leftovers is! List<String>) {
        throw StateError('Nothing was staged or refused yet');
      }
      if (leftovers.isNotEmpty || ctx['staged'] != null) {
        throw StateError('Staging was not cleaned up: $leftovers');
      }
    })
    ..define(unpackedStepPhrases[5], (ctx, args) {
      final url = ctx['bundleUrl'];
      if (url is! Uri) throw StateError('No bundle is named yet');
      _host(ctx).answers.remove(url);
    })
    ..define(unpackedStepPhrases[6], (ctx, args) async {
      final staged = ctx['staged'];
      if (staged is! StagedPackage) {
        throw StateError('The package was rejected: ${ctx['errors']}');
      }
      final files = ctx['unpackedFiles']! as Map<String, List<int>>;
      final scratch = ctx['scratch']! as Directory;
      final archiveBase = Directory('${scratch.path}/archive')..createSync();
      final archive = await ArchiveReader(stagingBase: archiveBase).readBytes(
        buildZip([
          for (final f in staged.files) ZipEntry(f.name, files[f.name]!),
        ]),
      );
      final expected = await _shape(archive);
      final actual = await _shape(staged);
      await archive.discard();
      if (jsonEncode(actual) != jsonEncode(expected)) {
        throw StateError(
          'Unpacked staging differs from the archive:\n$actual\n$expected',
        );
      }
    })
    ..define(unpackedStepPhrases[7], (ctx, args) {
      final code = args[0]! as String;
      final errors = ctx['errors'];
      if (errors is! List<PackageError> || errors.isEmpty) {
        throw StateError('The package was not refused');
      }
      if (errors.first.codeName != code) {
        throw StateError('Expected $code, got $errors');
      }
    })
    ..define(unpackedStepPhrases[8], (ctx, args) {
      final host = args[0]! as String;
      final hit = _host(ctx).requested.where((u) => u.host == host).toList();
      if (hit.isNotEmpty) throw StateError('Requested from $host: $hit');
    })
    ..define(unpackedStepPhrases[9], (ctx, args) {
      final url = Uri.parse(args[0]! as String);
      final requested = _host(ctx).requested;
      if (!requested.contains(url)) {
        throw StateError('$url was not requested: $requested');
      }
    })
    ..define(unpackedStepPhrases[10], (ctx, args) async {
      await _stage(ctx);
      // Only the requests and the outcome matter here.
      final staged = ctx['staged'];
      if (staged is StagedPackage) await staged.discard();
      ctx['staged'] = null;
      _cleanUp(ctx);
    })
    ..define(unpackedStepPhrases[11], (ctx, args) => _stage(ctx));
}

Map<String, List<int>> _defaultFiles() => {
  for (final e in packageEntries()) e.name: e.data,
};

FakeUnpackedHost _host(ScenarioContext ctx) {
  final host = ctx['unpackedHost'];
  if (host is! FakeUnpackedHost) throw StateError('No unpacked package yet');
  return host;
}

/// Stages from the scenario's host into a fresh scratch directory and
/// records the outcome, the way "the host reads the archive" does.
Future<void> _stage(ScenarioContext ctx) async {
  final scratch = Directory.systemTemp.createTempSync('golpo_bdd_unpacked_');
  final base = Directory('${scratch.path}/staging')..createSync();
  ctx
    ..['scratch'] = scratch
    ..['stagingBase'] = base
    ..['staged'] = null;
  final url = ctx['manifestUrl'];
  try {
    final staged = await UnpackedSource(
      stagingBase: base,
      fetcher: _host(ctx),
    ).stage(url is Uri ? url : testManifestUrl);
    ctx
      ..['staged'] = staged
      ..['errors'] = const <PackageError>[];
  } on PackageException catch (e) {
    ctx['errors'] = e.errors;
  }
  ctx['leftovers'] = [
    for (final e in base.listSync()) e.path.substring(base.path.length),
  ];
  if (ctx['staged'] == null) _cleanUp(ctx);
}

Future<List<Object>> _shape(StagedPackage staged) async => [
  for (final f in staged.files)
    [
      f.role.name,
      f.name,
      f.size,
      f.sha256,
      base64.encode(await File(f.path).readAsBytes()),
    ],
  base64.encode(staged.manifestBytes),
];

void _cleanUp(ScenarioContext ctx) {
  final scratch = ctx['scratch'];
  if (scratch is Directory && scratch.existsSync()) {
    scratch.deleteSync(recursive: true);
  }
}
