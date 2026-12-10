// Tests of the unpacked-source adapter (task 1.14 of add-plugin-runtime;
// design D15; plugin-package spec, "Unpacked bundle reference", "Unpacked
// form size limits"). The host is a fake; every rejection is checked for
// staging residue and for writes outside staging.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fixture_set.dart';
import '../support/package_archive.dart';
import '../support/unpacked_host.dart';
import '../support/zip_builder.dart';

/// A sandbox per test: `parent/` holds `base/` (the staging base) and a
/// sentinel file; nothing outside `base/` may change.
class _Sandbox {
  _Sandbox(this.parent)
    : base = Directory('${parent.path}/base')..createSync(),
      sentinel = File('${parent.path}/sentinel.txt')..writeAsStringSync('keep');

  final Directory parent;
  final Directory base;
  final File sentinel;
  final writes = <(String, int)>[];

  UnpackedSource source(UnpackedFileFetcher fetcher) => UnpackedSource(
    stagingBase: base,
    fetcher: fetcher,
    onWrite: (name, bytes) => writes.add((name, bytes)),
  );

  int get bytesWritten => writes.fold(0, (sum, w) => sum + w.$2);
}

late _Sandbox _box;

/// The files of the default unpacked package (as [packageEntries]).
Map<String, List<int>> _files({
  bool withIcon = true,
  bool withSignature = true,
  List<int>? bundle,
  String bundleName = 'plugin.js',
}) => {
  for (final e in packageEntries(
    withIcon: withIcon,
    withSignature: withSignature,
    bundle: bundle,
    bundleName: bundleName,
  ))
    e.name: e.data,
};

/// The manifest bytes of a package naming [bundleName] and [iconName].
List<int> _manifestNaming(String bundleName, {String? iconName}) =>
    manifestBytes(bundleName: bundleName, iconName: iconName);

/// Stages from [host], expecting a [PackageException] with [code]; checks
/// that nothing was left and nothing outside staging changed.
Future<PackageError> _expectRejected(
  FakeUnpackedHost host,
  PackageErrorCode code, {
  Uri? manifestUrl,
  String? field,
}) async {
  final before = snapshot(_box.parent);
  try {
    await _box.source(host).stage(manifestUrl ?? testManifestUrl);
    fail('expected ${code.code}, but the package was staged');
  } on PackageException catch (e) {
    expect(
      e.error.code,
      code,
      reason: 'got ${e.errors.map((x) => '$x').join(', ')}',
    );
    if (field != null) expect(e.error.field, field);
    _expectNothingLeft(before);
    return e.error;
  }
}

/// Stages from [host], expecting [matcher] to match the thrown error.
Future<void> _expectThrows(
  FakeUnpackedHost host,
  Matcher matcher, {
  InstallCancellation? cancellation,
}) async {
  final before = snapshot(_box.parent);
  await expectLater(
    _box.source(host).stage(testManifestUrl, cancellation: cancellation),
    throwsA(matcher),
  );
  _expectNothingLeft(before);
}

void _expectNothingLeft(Map<String, int> before) {
  expect(_box.base.listSync(), isEmpty, reason: 'staging must be removed');
  expect(snapshot(_box.parent), before, reason: 'nothing written outside');
  expect(_box.sentinel.readAsStringSync(), 'keep');
}

/// What a staged package is, file by file, with the bytes on disk.
List<Object> _shape(StagedPackage staged) => [
  for (final f in staged.files)
    (
      f.role,
      f.name,
      f.size,
      f.sha256,
      base64.encode(File(f.path).readAsBytesSync()),
      File(f.path).parent.path == staged.directory.path,
    ),
  base64.encode(staged.manifestBytes),
  staged.directory.listSync().length,
];

/// A host serving exactly the files [staged] holds, beside the default
/// manifest URL.
Future<FakeUnpackedHost> _hostServing(StagedPackage staged) async =>
    FakeUnpackedHost.beside({
      for (final f in staged.files) f.name: await File(f.path).readAsBytes(),
    });

/// [bytes] with whitespace inserted after the opening brace to make it
/// exactly [length] bytes long (still the same JSON).
Uint8List _padJson(List<int> bytes, int length) => Uint8List.fromList([
  bytes.first,
  ...List<int>.filled(length - bytes.length, 0x20),
  ...bytes.skip(1),
]);

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('unpacked_source_test_');
    _box = _Sandbox(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('staging is identical to the archive reader', () {
    test('the default package, file by file and byte for byte', () async {
      final archive = await ArchiveReader(
        stagingBase: Directory('${tmp.path}/archive')..createSync(),
      ).readBytes(buildZip(packageEntries()));
      final host = FakeUnpackedHost.beside(_files());
      final unpacked = await _box.source(host).stage(testManifestUrl);
      expect(_shape(unpacked), _shape(archive));
      expect(unpacked.files.map((f) => f.name), [
        'manifest.json',
        'plugin.js',
        'icon.png',
        'signature',
      ]);
      expect(
        unpacked.directory.parent.path,
        _box.base.resolveSymbolicLinksSync(),
      );
      expect(unpacked.directory.path, contains('golpo-staging-'));
      expect(_box.bytesWritten, unpacked.files.fold(0, (s, f) => s + f.size));
      expect(_box.writes.first.$1, 'manifest.json');
      await unpacked.discard();
      expect(_box.base.listSync(), isEmpty);
    });

    test(
      'without icon or signature (the signature answers not found)',
      () async {
        final archive =
            await ArchiveReader(
              stagingBase: Directory('${tmp.path}/archive')..createSync(),
            ).readBytes(
              buildZip(packageEntries(withIcon: false, withSignature: false)),
            );
        final host = FakeUnpackedHost.beside(
          _files(withIcon: false, withSignature: false),
        );
        final unpacked = await _box.source(host).stage(testManifestUrl);
        expect(_shape(unpacked), _shape(archive));
        expect(unpacked.signature, isNull);
        expect(host.requested, [
          testManifestUrl,
          host.beside('plugin.js'),
          host.beside('signature'),
        ]);
      },
    );

    test('every good fixture stages and verifies the same both ways', () async {
      final set = FixtureSet.read();
      expect(set.good, isNotEmpty);
      for (final item in set.good) {
        final archive = await ArchiveReader(
          stagingBase: Directory('${tmp.path}/archive')..createSync(),
        ).readFile(set.fileOf(item));
        final host = await _hostServing(archive);
        final unpacked = await _box.source(host).stage(testManifestUrl);
        expect(_shape(unpacked), _shape(archive), reason: item.file);

        final viaArchive = await PackageVerifier(keyring: set.keyring)
            .verify(archive);
        final viaUnpacked = await PackageVerifier(keyring: set.keyring)
            .verify(unpacked);
        expect(trustName(viaUnpacked.trust), item.expected, reason: item.file);
        expect(trustName(viaUnpacked.trust), trustName(viaArchive.trust));
        expect(viaUnpacked.canonicalManifest, viaArchive.canonicalManifest);
        await archive.discard();
        await unpacked.discard();
      }
      expect(_box.base.listSync(), isEmpty);
    });

    test('every staged-but-tampered corpus package fails verification '
        'identically both ways', () async {
      final set = FixtureSet.read();
      var compared = 0;
      for (final item in set.corpus) {
        final StagedPackage archive;
        try {
          archive = await ArchiveReader(
            stagingBase: Directory('${tmp.path}/archive')..createSync(),
          ).readFile(set.fileOf(item));
        } on PackageException {
          continue; // refused by the archive layout: no unpacked analogue
        }
        final host = await _hostServing(archive);
        final unpacked = await _box.source(host).stage(testManifestUrl);
        expect(_shape(unpacked), _shape(archive), reason: item.file);
        Future<List<PackageError>> errorsOf(StagedPackage staged) async {
          try {
            await PackageVerifier(keyring: set.keyring).verify(staged);
            await staged.discard();
            return const [];
          } on PackageException catch (e) {
            return e.errors;
          }
        }

        final archiveErrors = await errorsOf(archive);
        expect(await errorsOf(unpacked), archiveErrors, reason: item.file);
        if (archiveErrors.isNotEmpty) {
          expect(
            archiveErrors.first.codeName,
            item.expected,
            reason: item.file,
          );
          compared++;
        }
      }
      // The corpus has tampered packages whose layout is fine (edited after
      // signing, hash mismatches, bad signatures).
      expect(compared, greaterThan(5));
      expect(_box.base.listSync(), isEmpty);
    });
  });

  group('the bundle is resolved beside the manifest', () {
    test('plugin.js beside https://example.org/p/manifest.json', () async {
      final host = FakeUnpackedHost.beside(_files());
      final staged = await _box.source(host).stage(testManifestUrl);
      expect(host.requested.map((u) => '$u'), [
        'https://example.org/p/manifest.json',
        'https://example.org/p/plugin.js',
        'https://example.org/p/icon.png',
        'https://example.org/p/signature',
      ]);
      await staged.discard();
    });

    test(
      'the manifest query is not carried over and the port is kept',
      () async {
        final url = Uri.parse('https://example.org:8443/a/b/manifest.json?x=1');
        final host = FakeUnpackedHost.beside(_files(), manifestUrl: url);
        final staged = await _box.source(host).stage(url);
        expect(host.requested.skip(1).map((u) => '$u'), [
          'https://example.org:8443/a/b/plugin.js',
          'https://example.org:8443/a/b/icon.png',
          'https://example.org:8443/a/b/signature',
        ]);
        await staged.discard();
      },
    );

    test('the manifest URL must be an https file URL', () async {
      for (final bad in [
        'http://example.org/p/manifest.json',
        'https://example.org/p/',
        'https://user@example.org/p/manifest.json',
        'https://example.org/p/manifest.json#x',
        'https://127.0.0.1/p/manifest.json',
        'file:///p/manifest.json',
      ]) {
        final host = FakeUnpackedHost.beside(_files());
        await expectLater(
          _box.source(host).stage(Uri.parse(bad)),
          throwsArgumentError,
          reason: bad,
        );
        expect(host.requested, isEmpty, reason: bad);
      }
    });
  });

  group('bundle names', () {
    // (name, expected code; null when accepted)
    const other = PackageErrorCode.packageBundleOtherHost;
    const invalid = PackageErrorCode.packageBundlePathInvalid;
    final table = <(String, PackageErrorCode?)>[
      ('plugin.js', null),
      ('Plugin-1.0_min.js', null),
      ('a..js', null),
      ('${'a' * 97}.js', null), // 100 characters
      ('${'a' * 98}.js', invalid), // 101 characters
      // Absolute URLs and authorities.
      ('https://evil.example/plugin.js', other),
      ('HTTPS://EVIL.EXAMPLE/plugin.js', other),
      ('http://evil.example/plugin.js', other),
      ('//evil.example/plugin.js', other),
      (r'\\evil.example\plugin.js', other),
      (r'/\evil.example/plugin.js', other),
      (r'https:\\evil.example\plugin.js', other),
      ('https:/evil.example/plugin.js', other),
      ('https:///evil.example/plugin.js', other),
      ('http:evil.example/plugin.js', other),
      (' https://evil.example/plugin.js', other),
      ('\thttps://evil.example/plugin.js', other),
      ('ht\ttps://evil.example/plugin.js', other),
      ('https://ev\nil.example/plugin.js', other),
      ('https://%65vil.example/plugin.js', other),
      ('https://example.org@evil.example/plugin.js', other),
      (r'https://evil.example\@example.org/p/plugin.js', other),
      ('https://example.org.evil.example/p/plugin.js', other),
      ('https://[::1]/plugin.js', other),
      ('https://127.0.0.1/plugin.js', other),
      ('http://example.org/p/plugin.js', other), // another scheme
      ('https://example.org:8443/p/plugin.js', other), // another port
      ('wss://example.org/p/plugin.js', other),
      ('ftp://evil.example/plugin.js', other),
      ('file://evil.example/plugin.js', other),
      ('foo://evil.example/plugin.js', other),
      // Same origin, but absolute: still refused.
      ('https://example.org/p/plugin.js', invalid),
      ('https://EXAMPLE.org./p/plugin.js', invalid),
      ('https://example.org:443/p/plugin.js', invalid),
      ('https://user:pw@example.org/p/plugin.js', invalid),
      ('https:plugin.js', invalid),
      // Other schemes without a host.
      ('data:text/javascript,globalThis.plugin={}', invalid),
      ('javascript:alert(1)', invalid),
      ('file:///etc/passwd', invalid),
      ('blob:https://example.org/uuid', invalid),
      ('C:plugin.js', invalid),
      (r'C:\plugin.js', invalid),
      // Paths.
      ('../other/plugin.js', invalid),
      ('..', invalid),
      ('.', invalid),
      ('./plugin.js', invalid),
      ('sub/plugin.js', invalid),
      ('/plugin.js', invalid),
      ('/p/plugin.js', invalid),
      ('plugin.js/', invalid),
      (r'..\plugin.js', invalid),
      (r'sub\plugin.js', invalid),
      ('%2e%2e/plugin.js', invalid),
      ('%2E%2E%2Fplugin.js', invalid),
      ('%252e%252e%252fplugin.js', invalid),
      ('.%2e/plugin.js', invalid),
      ('..%2fplugin.js', invalid),
      ('..%5cplugin.js', invalid),
      ('plugin%2ejs', invalid),
      ('%70lugin.js', invalid),
      ('.../plugin.js', invalid),
      ('.. /plugin.js', invalid),
      ('../ plugin.js', invalid),
      ('\uFF0E\uFF0E/plugin.js', invalid), // fullwidth dots
      ('\u2025/plugin.js', invalid), // two-dot leader
      // Query, fragment and stray characters.
      ('plugin.js?x=1', invalid),
      ('plugin.js#x', invalid),
      ('plugin.js?', invalid),
      ('plugin.js ', invalid),
      (' plugin.js', invalid),
      ('plugin.js.', invalid),
      ('plugin.js\u0000', invalid),
      ('plugin\u0000.js', invalid),
      ('plugin\n.js', invalid),
      ('\u202Esj.nigulp', invalid),
      ('plugin\u200B.js', invalid),
      ('plugín.js', invalid),
      ('ｐlugin.js', invalid),
      ('.plugin.js', invalid),
      ('-plugin.js', invalid),
      ('_plugin.js', invalid),
      ('plugin.js:stream', invalid),
      ('plugin;.js', invalid),
      ('~/plugin.js', invalid),
      // Not a bundle file name.
      ('', invalid),
      ('plugin', invalid),
      ('plugin.mjs', invalid),
      ('plugin.JS', invalid),
      ('plugin.js.png', invalid),
      ('manifest.json', invalid),
      ('signature', invalid),
    ];

    for (final (name, code) in table) {
      final label = jsonEncode(name);
      test(
        '$label ${code == null ? 'is accepted' : 'is ${code.code}'}',
        () async {
          expect(
            unpackedBundleNameError(name, testManifestUrl)?.code,
            code,
            reason: label,
          );
          final files = _files()
            ..['manifest.json'] = _manifestNaming(name, iconName: 'icon.png');
          final host = FakeUnpackedHost.beside(files);
          // Whatever a naive resolution would hit is served, so only the
          // adapter's rule keeps it from being fetched.
          final naive = Uri.tryParse(name);
          if (naive != null &&
              testManifestUrl.resolveUri(naive) != testManifestUrl) {
            host.answers[testManifestUrl.resolveUri(naive)] = serveBytes(
              utf8.encode(bundleSource),
            );
          }
          if (code == null) {
            final staged = await _box.source(host).stage(testManifestUrl);
            expect(staged.bundle.name, name);
            expect(host.requested[1], testManifestUrl.resolve(name));
            await staged.discard();
            return;
          }
          final error = await _expectRejected(host, code, field: 'bundle.file');
          expect(host.requested, [
            testManifestUrl,
          ], reason: 'nothing but the manifest may be requested');
          expect(error.value, isNotNull);
        },
      );
    }

    test('an absolute bundle URL fetches nothing from that host', () async {
      final evil = Uri.parse('https://evil.example/plugin.js');
      final files = _files()..['manifest.json'] = _manifestNaming('$evil');
      final host = FakeUnpackedHost.beside(files);
      host.answers[evil] = serveBytes(utf8.encode(bundleSource));
      final error = await _expectRejected(
        host,
        PackageErrorCode.packageBundleOtherHost,
      );
      expect(error.value, '$evil');
      expect(host.requested.where((u) => u.host == 'evil.example'), isEmpty);
    });

    test('a very long hostile name is quoted printably and bounded', () async {
      final name = '../${'\u202E' * 10}${'x' * 100000}';
      final files = _files()..['manifest.json'] = _manifestNaming(name);
      final error = await _expectRejected(
        FakeUnpackedHost.beside(files),
        PackageErrorCode.packageBundlePathInvalid,
      );
      expect(error.value!.length, lessThanOrEqualTo(maxEntryNameBytes + 1));
      expect(error.value, isNot(contains('\u202E')));
    });

    test('a non-string or absent bundle name fails as in an archive', () async {
      for (final (bundle, code) in [
        (
          <String, Object?>{'file': 7, 'sha256': 'a' * 64},
          PackageErrorCode.manifestInvalidField,
        ),
        (
          <String, Object?>{'sha256': 'a' * 64},
          PackageErrorCode.manifestMissingField,
        ),
        ('plugin.js', PackageErrorCode.manifestInvalidField),
      ]) {
        final files = _files()
          ..['manifest.json'] = manifestBytes(overrides: {'bundle': bundle});
        await _expectRejected(FakeUnpackedHost.beside(files), code);
      }
    });
  });

  group('icon names', () {
    for (final name in [
      '../icon.png',
      'https://evil.example/icon.png',
      '//evil.example/icon.png',
      'img/icon.png',
      'icon.png?x',
      '%2e%2e/icon.png',
      'icon.gif',
      'signature',
      'PLUGIN.js',
      'manifest.json',
    ]) {
      test('${jsonEncode(name)} is manifest.invalid-field', () async {
        final files = _files()
          ..['manifest.json'] = _manifestNaming('plugin.js', iconName: name);
        final host = FakeUnpackedHost.beside(files);
        await _expectRejected(
          host,
          PackageErrorCode.manifestInvalidField,
          field: 'icon.file',
        );
        expect(host.requested, [testManifestUrl]);
      });
    }
  });

  group('missing files', () {
    test('a missing bundle is package.bundle-missing naming it', () async {
      final files = _files()..remove('plugin.js');
      final error = await _expectRejected(
        FakeUnpackedHost.beside(files),
        PackageErrorCode.packageBundleMissing,
        field: 'plugin.js',
      );
      expect(error.message, contains('plugin.js'));
    });

    test('a missing icon is manifest.invalid-field as in an archive', () async {
      final files = _files()..remove('icon.png');
      await _expectRejected(
        FakeUnpackedHost.beside(files),
        PackageErrorCode.manifestInvalidField,
        field: 'icon.file',
      );
    });

    test('a missing manifest is package.unreadable naming it', () async {
      final files = _files()..remove('manifest.json');
      final host = FakeUnpackedHost.beside(files);
      await _expectRejected(
        host,
        PackageErrorCode.packageUnreadable,
        field: 'manifest.json',
      );
      expect(host.requested, [testManifestUrl]);
    });

    test('a missing signature means unsigned', () async {
      final files = _files()..remove('signature');
      final staged = await _box
          .source(FakeUnpackedHost.beside(files))
          .stage(testManifestUrl);
      expect(staged.files.map((f) => f.name), [
        'manifest.json',
        'plugin.js',
        'icon.png',
      ]);
      await staged.discard();
    });
  });

  group('fetch failures', () {
    for (final failure in UnpackedFetchFailure.values) {
      test(
        '${failure.name} on the bundle raises '
        '${failure == UnpackedFetchFailure.tooLarge ? 'package.too-large' : 'UnpackedFetchException'}',
        () async {
          final host = FakeUnpackedHost.beside(_files());
          host.answers[host.beside('plugin.js')] = serveFailure(failure);
          if (failure == UnpackedFetchFailure.tooLarge) {
            await _expectRejected(
              host,
              PackageErrorCode.packageTooLarge,
              field: 'plugin.js',
            );
            return;
          }
          await _expectThrows(
            host,
            isA<UnpackedFetchException>()
                .having((e) => e.fileName, 'fileName', 'plugin.js')
                .having((e) => e.failure, 'failure', failure),
          );
        },
      );

      test('${failure.name} on the signature is '
          'package.signature-unavailable', () async {
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('signature')] = serveFailure(failure);
        await _expectRejected(
          host,
          PackageErrorCode.packageSignatureUnavailable,
          field: 'signature',
        );
      });
    }

    test(
      'a manifest that cannot be fetched raises UnpackedFetchException',
      () async {
        final host = FakeUnpackedHost.beside(_files());
        host.answers[testManifestUrl] = serveFailure(
          UnpackedFetchFailure.offline,
        );
        await _expectThrows(
          host,
          isA<UnpackedFetchException>().having(
            (e) => e.fileName,
            'fileName',
            'manifest.json',
          ),
        );
        expect(host.requested, [testManifestUrl]);
      },
    );

    test(
      'an icon that cannot be fetched raises UnpackedFetchException',
      () async {
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('icon.png')] = serveFailure(
          UnpackedFetchFailure.httpStatus,
        );
        await _expectThrows(
          host,
          isA<UnpackedFetchException>().having(
            (e) => e.fileName,
            'fileName',
            'icon.png',
          ),
        );
      },
    );

    test('a body that breaks off mid-way', () async {
      final host = FakeUnpackedHost.beside(_files());
      host.answers[host.beside('plugin.js')] = serveBrokenBody([0x20]);
      await _expectThrows(
        host,
        isA<UnpackedFetchException>().having(
          (e) => e.failure,
          'failure',
          UnpackedFetchFailure.other,
        ),
      );
      final host2 = FakeUnpackedHost.beside(_files());
      host2.answers[host2.beside('signature')] = serveBrokenBody([0x7B]);
      await _expectRejected(
        host2,
        PackageErrorCode.packageSignatureUnavailable,
      );
    });

    test('a fetcher that throws counts as a failure', () async {
      final host = FakeUnpackedHost.beside(_files());
      host.answers[host.beside('plugin.js')] = (_) =>
          Future.error(const SocketException('boom'));
      await _expectThrows(
        host,
        isA<UnpackedFetchException>().having(
          (e) => e.failure,
          'failure',
          UnpackedFetchFailure.other,
        ),
      );
    });
  });

  group('redirects', () {
    test('a redirect to an https download host is followed', () async {
      final host = FakeUnpackedHost.beside(_files());
      host.answers[host.beside('plugin.js')] = serveBytes(
        utf8.encode(bundleSource),
        finalUrl: Uri.parse('https://objects.cdn.example/abc?token=1'),
        redirects: fetchMaxRedirects,
      );
      final staged = await _box.source(host).stage(testManifestUrl);
      // Staged under the manifest's name, never the final URL's.
      expect(staged.bundle.name, 'plugin.js');
      await staged.discard();
    });

    for (final (label, finalUrl, redirects) in [
      ('to http', 'http://example.org/p/plugin.js', 1),
      ('with user info', 'https://u:p@cdn.example/plugin.js', 1),
      ('to a file URL', 'file:///etc/passwd', 1),
      ('without a host', 'https:///plugin.js', 1),
      (
        'after too many hops',
        'https://cdn.example/plugin.js',
        fetchMaxRedirects + 1,
      ),
      ('with a negative hop count', 'https://cdn.example/plugin.js', -1),
    ]) {
      test('a bundle redirected $label is refused', () async {
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('plugin.js')] = serveBytes(
          utf8.encode(bundleSource),
          finalUrl: Uri.parse(finalUrl),
          redirects: redirects,
        );
        await _expectThrows(
          host,
          isA<UnpackedFetchException>().having(
            (e) => e.failure,
            'failure',
            UnpackedFetchFailure.redirectRefused,
          ),
        );
      });

      test('a signature redirected $label is signature-unavailable', () async {
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('signature')] = serveBytes(
          signatureBytes,
          finalUrl: Uri.parse(finalUrl),
          redirects: redirects,
        );
        await _expectRejected(
          host,
          PackageErrorCode.packageSignatureUnavailable,
        );
      });
    }

    test('a manifest redirected to http is refused', () async {
      final host = FakeUnpackedHost.beside(_files());
      host.answers[testManifestUrl] = serveBytes(
        _files()['manifest.json']!,
        finalUrl: Uri.parse('http://example.org/p/manifest.json'),
        redirects: 1,
      );
      await _expectThrows(host, isA<UnpackedFetchException>());
    });
  });

  group('budgets', () {
    test(
      'a manifest of exactly 256 KB is read; one byte more is too large',
      () async {
        final exact = _padJson(_files()['manifest.json']!, maxManifestBytes);
        final ok = await _box
            .source(
              FakeUnpackedHost.beside({..._files(), 'manifest.json': exact}),
            )
            .stage(testManifestUrl);
        expect(ok.manifest.size, maxManifestBytes);
        await ok.discard();

        final over = _padJson(_files()['manifest.json']!, maxManifestBytes + 1);
        final host = FakeUnpackedHost.beside({
          ..._files(),
          'manifest.json': over,
        });
        await _expectRejected(
          host,
          PackageErrorCode.packageTooLarge,
          field: 'manifest.json',
        );
        expect(host.requested, [testManifestUrl]);
      },
    );

    test('a manifest whose declared length lies is cut at the limit', () async {
      final produced = <int>[];
      final host = FakeUnpackedHost.beside(_files());
      host.answers[testManifestUrl] = serveEndless(
        chunk: 1024,
        declaredLength: 10,
        produced: produced,
      );
      await _expectRejected(host, PackageErrorCode.packageTooLarge);
      expect(
        produced.fold(0, (a, b) => a + b),
        lessThanOrEqualTo(maxManifestBytes + 2 * 1024),
      );
    });

    test(
      'a declared length over the limit is refused before reading',
      () async {
        final produced = <int>[];
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('plugin.js')] = serveEndless(
          declaredLength: maxPackageBytes + 1,
          produced: produced,
        );
        await _expectRejected(
          host,
          PackageErrorCode.packageTooLarge,
          field: 'plugin.js',
        );
        // At most the first chunk is produced while the response is released.
        expect(produced.length, lessThanOrEqualTo(1));
      },
    );

    test('the four files may total exactly 5 MB, not one byte more', () async {
      Map<String, List<int>> filesTotalling(int total) {
        final manifestLength = _files()['manifest.json']!.length;
        final bundle = List<int>.filled(
          total - manifestLength - pngIcon.length - signatureBytes.length,
          0x20,
        );
        return _files(bundle: bundle);
      }

      final exact = filesTotalling(maxPackageBytes);
      final staged = await _box
          .source(FakeUnpackedHost.beside(exact, chunkSize: 64 * 1024))
          .stage(testManifestUrl);
      expect(staged.files.fold(0, (s, f) => s + f.size), maxPackageBytes);
      await staged.discard();

      _box.writes.clear();
      final over = filesTotalling(maxPackageBytes + 1);
      await _expectRejected(
        FakeUnpackedHost.beside(over, chunkSize: 64 * 1024),
        PackageErrorCode.packageTooLarge,
      );
      expect(_box.bytesWritten, lessThanOrEqualTo(maxPackageBytes));
    });

    test('a bundle that never ends stops at the budget', () async {
      final produced = <int>[];
      final host = FakeUnpackedHost.beside(_files());
      host.answers[host.beside('plugin.js')] = serveEndless(produced: produced);
      await _expectRejected(
        host,
        PackageErrorCode.packageTooLarge,
        field: 'plugin.js',
      );
      expect(_box.bytesWritten, lessThanOrEqualTo(maxPackageBytes));
      expect(
        produced.fold(0, (a, b) => a + b),
        lessThanOrEqualTo(maxPackageBytes + 2 * 64 * 1024),
      );
      // Nothing after the bundle was requested.
      expect(host.requested.last, host.beside('plugin.js'));
    });

    test(
      'an icon of exactly 256 KB is staged; one byte more is too large',
      () async {
        Map<String, List<int>> withIcon(int size) {
          final icon = [
            ...pngIcon,
            ...List<int>.filled(size - pngIcon.length, 1),
          ];
          return {
            ..._files(),
            'icon.png': icon,
            'manifest.json': manifestBytes(iconName: 'icon.png', icon: icon),
          };
        }

        final staged = await _box
            .source(FakeUnpackedHost.beside(withIcon(maxIconBytes)))
            .stage(testManifestUrl);
        expect(staged.icon!.size, maxIconBytes);
        await staged.discard();
        await _expectRejected(
          FakeUnpackedHost.beside(withIcon(maxIconBytes + 1)),
          PackageErrorCode.packageTooLarge,
          field: 'icon.png',
        );
      },
    );

    test(
      'an oversized signature is signature-unavailable, never unsigned',
      () async {
        final big = List<int>.filled(maxSignatureBytes + 1, 0x20);
        await _expectRejected(
          FakeUnpackedHost.beside({..._files(), 'signature': big}),
          PackageErrorCode.packageSignatureUnavailable,
        );
        final exact = List<int>.filled(maxSignatureBytes, 0x20);
        final staged = await _box
            .source(FakeUnpackedHost.beside({..._files(), 'signature': exact}))
            .stage(testManifestUrl);
        expect(staged.signature!.size, maxSignatureBytes);
        await staged.discard();
      },
    );

    test('a slow drip of one-byte chunks stages the same bytes', () async {
      final archive = await ArchiveReader(
        stagingBase: Directory('${tmp.path}/archive')..createSync(),
      ).readBytes(buildZip(packageEntries()));
      final staged = await _box
          .source(FakeUnpackedHost.beside(_files(), chunkSize: 1))
          .stage(testManifestUrl);
      expect(_shape(staged), _shape(archive));
      await staged.discard();
    });

    test(
      'a producer reusing its buffer cannot change what was staged',
      () async {
        final bundle = utf8.encode(bundleSource);
        final host = FakeUnpackedHost.beside(_files());
        host.answers[host.beside('plugin.js')] = (url) async {
          final buffer = Uint8List(1);
          return FetchedFile(
            finalUrl: url,
            body: () async* {
              for (final b in bundle) {
                buffer[0] = b;
                yield buffer;
              }
            }(),
          );
        };
        final staged = await _box.source(host).stage(testManifestUrl);
        expect(File(staged.bundle.path).readAsBytesSync(), bundle);
        expect(staged.bundle.sha256, sha256Hex(bundle));
        await staged.discard();
      },
    );
  });

  group('content checks as in an archive', () {
    test(
      'a bundle that is a zip archive is package.unexpected-entry',
      () async {
        final zip = buildZip(packageEntries());
        await _expectRejected(
          FakeUnpackedHost.beside(_files(bundle: zip)),
          PackageErrorCode.packageUnexpectedEntry,
          field: 'plugin.js',
        );
      },
    );

    test('an icon that is not a PNG is package.unexpected-entry', () async {
      await _expectRejected(
        FakeUnpackedHost.beside({
          ..._files(),
          'icon.png': utf8.encode('GIF89a'),
        }),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'icon.png',
      );
    });

    test('a manifest with a repeated key is manifest.duplicate-key', () async {
      final text = utf8.decode(_files()['manifest.json']!);
      final repeated = '${text.substring(0, text.length - 1)},"id":"x"}';
      await _expectRejected(
        FakeUnpackedHost.beside({
          ..._files(),
          'manifest.json': utf8.encode(repeated),
        }),
        PackageErrorCode.manifestDuplicateKey,
      );
    });
  });

  group('cancellation', () {
    test('cancelled before staging: nothing is requested', () async {
      final host = FakeUnpackedHost.beside(_files());
      final cancel = InstallCancellation()..cancel();
      await _expectThrows(
        host,
        isA<UnpackedStagingCancelled>(),
        cancellation: cancel,
      );
      expect(host.requested, isEmpty);
    });

    test('cancelled while the bundle stalls: the body is cancelled and '
        'staging removed', () async {
      final host = FakeUnpackedHost.beside(_files());
      final bodyCancelled = Completer<void>();
      final cancel = InstallCancellation();
      host.answers[host.beside('plugin.js')] = (url) async {
        final answer = await serveStalled([0x20], bodyCancelled)(url);
        Timer(const Duration(milliseconds: 50), cancel.cancel);
        return answer;
      };
      await _expectThrows(
        host,
        isA<UnpackedStagingCancelled>(),
        cancellation: cancel,
      );
      await bodyCancelled.future.timeout(const Duration(seconds: 5));
      expect(host.requested.last, host.beside('plugin.js'));
    });

    test('cancelled while a request is pending', () async {
      final host = FakeUnpackedHost.beside(_files());
      final cancel = InstallCancellation();
      final never = Completer<UnpackedFetchResult>();
      host.answers[host.beside('signature')] = (_) {
        Timer(const Duration(milliseconds: 50), cancel.cancel);
        return never.future;
      };
      await _expectThrows(
        host,
        isA<UnpackedStagingCancelled>(),
        cancellation: cancel,
      );
    });
  });
}
