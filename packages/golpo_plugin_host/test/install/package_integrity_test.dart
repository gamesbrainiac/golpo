import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/package_signer.dart';
import '../support/zip_builder.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('integrity_test_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('isSha256Hex', () {
    test('accepts exactly 64 lower-case hex digits', () {
      expect(isSha256Hex('0123456789abcdef' * 4), isTrue);
      for (final bad in [
        '',
        'a' * 63,
        'a' * 65,
        'A' * 64,
        '${'a' * 63}G',
        '${'a' * 63}\n',
        ' ${'a' * 63}',
        '0x${'a' * 62}',
      ]) {
        expect(isSha256Hex(bad), isFalse, reason: bad);
      }
    });
  });

  group('constantTimeEquals', () {
    test('compares by value and length', () {
      expect(constantTimeEquals('a' * 64, 'a' * 64), isTrue);
      expect(constantTimeEquals('a' * 64, '${'a' * 63}b'), isFalse);
      expect(constantTimeEquals('b${'a' * 63}', 'a' * 64), isFalse);
      expect(constantTimeEquals('a' * 64, 'a' * 63), isFalse);
      expect(constantTimeEquals('', ''), isTrue);
    });
  });

  group('checkHashDeclarations', () {
    Map<String, Object?> manifest(Map<String, Object?> sections) => {
      'id': 'org.example.x',
      ...sections,
    };

    test('well-formed declarations pass', () {
      expect(
        checkHashDeclarations(
          manifest({
            'bundle': {'file': 'plugin.js', 'sha256': 'a' * 64},
            'icon': {'file': 'icon.png', 'sha256': 'b' * 64},
          }),
        ),
        isEmpty,
      );
    });

    test('missing or null sha256 is package.hash-missing', () {
      for (final section in ['bundle', 'icon']) {
        for (final value in <Map<String, Object?>>[
          {'file': 'f'},
          {'file': 'f', 'sha256': null},
        ]) {
          final errors = checkHashDeclarations(manifest({section: value}));
          expect(errors, hasLength(1));
          expect(errors.single.code, PackageErrorCode.packageHashMissing);
          expect(errors.single.field, '$section.sha256');
        }
      }
    });

    test('a malformed string is manifest.invalid-field without the value', () {
      final errors = checkHashDeclarations(
        manifest({
          'bundle': {'file': 'plugin.js', 'sha256': '<b>${'A' * 61}'},
        }),
      );
      expect(errors.single.code, PackageErrorCode.manifestInvalidField);
      expect(errors.single.field, 'bundle.sha256');
      expect(errors.single.value, isNull);
      expect(errors.single.detail, isNot(contains('<b>')));
      expect(errors.single.message, isNot(contains('<b>')));
    });

    test('other shapes are left to the structural parser', () {
      expect(
        checkHashDeclarations(
          manifest({
            'bundle': 'plugin.js',
            'icon': {'file': 'icon.png', 'sha256': 5},
          }),
        ),
        isEmpty,
      );
      expect(checkHashDeclarations(manifest({})), isEmpty);
    });
  });

  group('sha256OfFile', () {
    test('hashes the file on disk', () async {
      final file = File('${tmp.path}/f')..writeAsBytesSync([1, 2, 3]);
      expect(await sha256OfFile(file.path), sha256Hex([1, 2, 3]));
    });

    test('stops past the limit', () async {
      final file = File('${tmp.path}/f')..writeAsBytesSync(List.filled(11, 0));
      await expectLater(
        sha256OfFile(file.path, maxBytes: 10),
        throwsA(
          isA<PackageException>().having(
            (e) => e.error.code,
            'code',
            PackageErrorCode.packageTooLarge,
          ),
        ),
      );
    });
  });

  group('checkIntegrity', () {
    Future<StagedPackage> stage(List<ZipEntry> entries) async {
      final base = Directory('${tmp.path}/s')..createSync(recursive: true);
      return ArchiveReader(stagingBase: base).readBytes(buildZip(entries));
    }

    PluginManifest manifestOf(StagedPackage staged) =>
        readManifestBytes(staged.manifestBytes).manifest!;

    test('returns the hashes of matching files', () async {
      final staged = await stage(await signedPackageEntries(null));
      final hashes = await checkIntegrity(staged, manifestOf(staged));
      expect(hashes.bundle, sha256Hex(utf8.encode(bundleSource)));
      expect(hashes.icon, sha256Hex(pngIcon));
    });

    test('names the file whose hash differs', () async {
      for (final (entries, field) in [
        (
          await signedPackageEntries(null, storedBundle: utf8.encode('x;')),
          'bundle.sha256',
        ),
        (
          await signedPackageEntries(null, storedIcon: [...pngIcon.take(8), 9]),
          'icon.sha256',
        ),
      ]) {
        final staged = await stage(entries);
        await expectLater(
          checkIntegrity(staged, manifestOf(staged)),
          throwsA(
            isA<PackageException>()
                .having(
                  (e) => e.error.code,
                  'code',
                  PackageErrorCode.packageHashMismatch,
                )
                .having((e) => e.error.field, 'field', field),
          ),
        );
      }
    });

    test('refuses a staged icon the manifest does not declare', () async {
      final withIcon = await stage(await signedPackageEntries(null));
      final noIcon = await stage(
        await signedPackageEntries(null, withIcon: false),
      );
      await expectLater(
        checkIntegrity(withIcon, manifestOf(noIcon)),
        throwsA(
          isA<PackageException>().having(
            (e) => e.error.code,
            'code',
            PackageErrorCode.packageUnexpectedEntry,
          ),
        ),
      );
      await expectLater(
        checkIntegrity(noIcon, manifestOf(withIcon)),
        throwsA(
          isA<PackageException>().having(
            (e) => e.error.code,
            'code',
            PackageErrorCode.manifestInvalidField,
          ),
        ),
      );
    });
  });
}
