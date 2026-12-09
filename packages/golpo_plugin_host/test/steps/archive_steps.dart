/// Steps for the archive layout scenarios of `features/plugin-package/`
/// (task 1.7 of add-plugin-runtime): they build archives with the zip test
/// writer and read them with the real [ArchiveReader] into a scratch
/// directory per scenario.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';

/// Size the decompression bomb really expands to (its headers claim less).
const _bombBytes = 32 * 1024 * 1024;

List<ZipEntry> _entries(ScenarioContext ctx) {
  final entries = ctx['archiveEntries'];
  if (entries is! List<ZipEntry>) {
    throw StateError('No archive yet: start with "a well-formed archive"');
  }
  return entries;
}

void registerArchiveSteps(StepRegistry registry) {
  registry
    ..define('an archive with entries:', (ctx, args) {
      final names = [for (final row in ctx.table ?? <List<String>>[]) row[0]];
      final bundleName = names.firstWhere(
        (n) => n.endsWith('.js'),
        orElse: () => throw StateError('The table names no .js bundle'),
      );
      final iconName = names.where((n) => n.startsWith('icon.')).firstOrNull;
      final bundle = utf8.encode(bundleSource);
      ctx['archiveEntries'] = <ZipEntry>[
        for (final name in names)
          switch (name) {
            'manifest.json' => ZipEntry(
              name,
              manifestBytes(
                bundleName: bundleName,
                bundle: bundle,
                iconName: iconName,
              ),
            ),
            'signature' => ZipEntry(name, signatureBytes),
            _ when name == bundleName => ZipEntry(name, bundle),
            _ when name == iconName => ZipEntry(name, pngIcon),
            _ => ZipEntry(name, utf8.encode('content of $name')),
          },
      ];
    })
    ..define('a well-formed archive', (ctx, args) {
      ctx['archiveEntries'] = packageEntries();
    })
    ..define('a well-formed archive whose entries would expand beyond 5 MB', (
      ctx,
      args,
    ) {
      // A decompression bomb with plausible headers: the bundle claims a size
      // inside the budget, but its deflate stream expands to 32 MB.
      final bomb = List<int>.filled(_bombBytes, 0x20);
      const claimed = maxPackageBytes - 64 * 1024;
      ctx['archiveEntries'] = [
        for (final e in packageEntries())
          if (e.name == 'plugin.js')
            ZipEntry(
              'plugin.js',
              bomb,
              compressedData: deflateRaw(bomb),
              uncompressedSize: claimed,
              crc: 0,
            )
          else
            e,
      ];
    })
    ..define('the archive also contains the entry {string}', (ctx, args) {
      final name = args[0]! as String;
      ctx['archiveEntries'] = [
        ..._entries(ctx),
        ZipEntry(name, utf8.encode('payload of $name')),
      ];
    })
    ..define('the host reads the archive', (ctx, args) async {
      final scratch = Directory.systemTemp.createTempSync('golpo_bdd_archive_');
      final base = Directory('${scratch.path}/staging')..createSync();
      final writes = <int>[];
      final reader = ArchiveReader(
        stagingBase: base,
        onWrite: (_, bytes) => writes.add(bytes),
      );
      ctx
        ..['scratch'] = scratch
        ..['stagingBase'] = base
        ..['writes'] = writes;
      try {
        final staged = await reader.readBytes(buildZip(_entries(ctx)));
        ctx
          ..['staged'] = staged
          ..['errors'] = const <PackageError>[];
      } on PackageException catch (e) {
        ctx['errors'] = e.errors;
      }
      // Capture the file system footprint now. A rejected read leaves nothing
      // to inspect, so its scratch directory is removed straight away; an
      // accepted one is removed by the step that checks the staged files.
      ctx
        ..['afterRead'] = snapshot(scratch)
        ..['leftovers'] = [
          for (final e in base.listSync()) e.path.substring(base.path.length),
        ];
      if (ctx['staged'] == null) _cleanUp(ctx);
    })
    ..define('the package proceeds to manifest validation', (ctx, args) {
      final staged = ctx['staged'];
      if (staged is! StagedPackage) {
        throw StateError('The package was rejected: ${ctx['errors']}');
      }
      final names = staged.files.map((f) => f.name).toList();
      for (final f in staged.files) {
        if (!File(f.path).existsSync()) {
          throw StateError('Staged file ${f.name} is missing');
        }
      }
      final result = readManifestBytes(staged.manifestBytes);
      if (!result.isValid) {
        throw StateError('Staged manifest is not readable: ${result.errors}');
      }
      if (result.manifest!.bundle.file != staged.bundle.name) {
        throw StateError('Staged bundle $names does not match the manifest');
      }
      _cleanUp(ctx);
    })
    ..define(
      'the host rejects the package with error {string} naming {string}',
      (ctx, args) {
        final code = args[0]! as String;
        final name = args[1]! as String;
        final errors = ctx['errors'];
        if (errors is! List<PackageError> || errors.isEmpty) {
          throw StateError('The package was not rejected');
        }
        final match = errors.any(
          (e) => e.codeName == code && (e.field == name || e.value == name),
        );
        if (!match) {
          throw StateError('Expected $code naming $name, got $errors');
        }
        _requireNothingLeft(ctx);
      },
    )
    ..define('nothing is written outside the staging area', (ctx, args) {
      _requireNothingLeft(ctx);
      // The reader's only footprint is the staging base it was given (empty
      // again): in particular `../../manifest.json` from the staging
      // directory would land beside it in the scratch directory.
      final after = ctx['afterRead']! as Map<String, int>;
      if (after.keys.any((p) => p != '/staging')) {
        throw StateError('Files appeared outside staging: ${after.keys}');
      }
    })
    ..define('the host stops extracting at the limit', (ctx, args) {
      final written = (ctx['writes']! as List<int>).fold(0, (a, b) => a + b);
      if (written > maxPackageBytes) {
        throw StateError('$written bytes were written, over the 5 MB budget');
      }
      if (written >= _bombBytes) {
        throw StateError('The bomb was fully extracted');
      }
      _requireNothingLeft(ctx);
    });
}

/// The staging base was empty after the read: a rejected package leaves
/// nothing behind.
void _requireNothingLeft(ScenarioContext ctx) {
  final leftovers = ctx['leftovers'];
  if (leftovers is! List<String>) throw StateError('The archive was not read');
  if (leftovers.isNotEmpty) {
    throw StateError('Staging was not cleaned up: $leftovers');
  }
}

void _cleanUp(ScenarioContext ctx) {
  final scratch = ctx['scratch'];
  if (scratch is Directory && scratch.existsSync()) {
    scratch.deleteSync(recursive: true);
  }
}
