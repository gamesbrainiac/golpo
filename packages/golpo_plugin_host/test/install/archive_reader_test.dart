import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/src/install/crc32.dart';
import 'package:test/test.dart';

import '../support/package_archive.dart';
import '../support/zip_builder.dart';

/// A sandbox per test: `parent/` holds `base/` (the injected staging base)
/// and a sentinel file. After every read the parent must be unchanged apart
/// from what a successful read staged inside `base/`.
class _Sandbox {
  _Sandbox(this.parent)
    : base = Directory('${parent.path}/base')..createSync(),
      sentinel = File('${parent.path}/sentinel.txt')..writeAsStringSync('keep');

  final Directory parent;
  final Directory base;
  final File sentinel;
  final writes = <(String, int)>[];

  ArchiveReader reader() => ArchiveReader(
    stagingBase: base,
    onWrite: (name, bytes) => writes.add((name, bytes)),
  );

  int get bytesWritten => writes.fold(0, (sum, w) => sum + w.$2);
}

late _Sandbox _box;

/// Reads [archive] expecting a rejection with [code]; asserts nothing was
/// left behind and nothing outside staging changed. Returns the error.
Future<PackageError> expectRejected(
  List<int> archive,
  PackageErrorCode code, {
  String? field,
}) async {
  final before = snapshot(_box.parent);
  try {
    await _box.reader().readBytes(archive);
    fail('expected ${code.code}, but the archive was accepted');
  } on PackageException catch (e) {
    expect(
      e.error.code,
      code,
      reason: 'got ${e.errors.map((x) => '$x').join(', ')}',
    );
    if (field != null) expect(e.error.field, field);
    expect(
      _box.base.listSync(),
      isEmpty,
      reason: 'staging must be removed after a failure',
    );
    expect(snapshot(_box.parent), before, reason: 'nothing written outside');
    expect(_box.sentinel.readAsStringSync(), 'keep');
    return e.error;
  }
}

/// A well-formed package with [extra] entries appended.
Uint8List packageWith(List<ZipEntry> extra) =>
    buildZip([...packageEntries(), ...extra]);

/// A well-formed package whose bundle entry is replaced by [bundle].
Uint8List packageWithBundle(ZipEntry bundle) {
  final entries = packageEntries();
  return buildZip([
    for (final e in entries)
      if (e.name == 'plugin.js') bundle else e,
  ]);
}

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('archive_reader_test_');
    _box = _Sandbox(tmp);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('crc32 matches the standard check value', () {
    expect(Crc32.of(ascii.encode('123456789')), 0xCBF43926);
  });

  group('well-formed packages', () {
    test('stages manifest, bundle, icon and signature with hashes', () async {
      final staged = await _box.reader().readBytes(buildZip(packageEntries()));
      expect(staged.files.map((f) => f.name), [
        'manifest.json',
        'plugin.js',
        'icon.png',
        'signature',
      ]);
      expect(
        staged.directory.parent.path,
        _box.base.resolveSymbolicLinksSync(),
      );
      expect(
        staged.directory.listSync().map((e) => e.uri.pathSegments.last).toSet(),
        {'manifest.json', 'plugin.js', 'icon.png', 'signature'},
      );
      final bundle = File(staged.bundle.path).readAsBytesSync();
      expect(utf8.decode(bundle), bundleSource);
      expect(staged.bundle.size, bundle.length);
      expect(staged.bundle.sha256, sha256Hex(bundle));
      expect(staged.icon!.sha256, sha256Hex(pngIcon));
      expect(staged.signature!.size, signatureBytes.length);
      expect(readManifestBytes(staged.manifestBytes).isValid, isTrue);
      expect(staged.manifest.sha256, sha256Hex(staged.manifestBytes));
      expect(_box.bytesWritten, staged.files.fold(0, (s, f) => s + f.size));
      await staged.discard();
      expect(_box.base.listSync(), isEmpty);
    });

    test('stored entries and a package without icon or signature', () async {
      final staged = await _box.reader().readBytes(
        buildZip(
          packageEntries(withIcon: false, withSignature: false, method: 0),
        ),
      );
      expect(staged.files.map((f) => f.name), ['manifest.json', 'plugin.js']);
      expect(staged.icon, isNull);
      expect(staged.signature, isNull);
    });

    test('every read gets a fresh, unpredictable staging directory', () async {
      final archive = buildZip(packageEntries());
      final a = await _box.reader().readBytes(archive);
      final b = await _box.reader().readBytes(archive);
      expect(a.directory.path, isNot(b.directory.path));
      expect(a.directory.path, contains('golpo-staging-'));
      expect(
        a.directory.path.split('golpo-staging-').last.length,
        greaterThanOrEqualTo(6),
      );
    });

    test('reads from a stream and from a file', () async {
      final archive = buildZip(packageEntries());
      final fromStream = await _box.reader().readStream(
        Stream.fromIterable([
          archive.sublist(0, 10),
          archive.sublist(10, 100),
          archive.sublist(100),
        ]),
      );
      expect(fromStream.files, hasLength(4));
      final file = File('${tmp.path}/p.golpo')..writeAsBytesSync(archive);
      final fromFile = await _box.reader().readFile(file);
      expect(fromFile.bundle.sha256, fromStream.bundle.sha256);
    });

    test('a bundle of exactly the 5 MB budget is accepted', () async {
      final manifest = manifestBytes(
        bundle: List<int>.filled(maxPackageBytes - 4096, 0x20),
      );
      final bundle = List<int>.filled(maxPackageBytes - manifest.length, 0x20);
      final staged = await _box.reader().readBytes(
        buildZip([
          ZipEntry('manifest.json', manifestBytes(bundle: bundle)),
          ZipEntry('plugin.js', bundle),
        ]),
      );
      expect(
        staged.files.fold(0, (s, f) => s + f.size),
        lessThanOrEqualTo(maxPackageBytes),
      );
    });
  });

  group('entry allowlist', () {
    test('an extra entry is rejected and named', () async {
      await expectRejected(
        packageWith([
          ZipEntry('lib/native.so', [1, 2, 3]),
        ]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'lib/native.so',
      );
    });

    test('a flat extra file not named by the manifest is rejected', () async {
      await expectRejected(
        packageWith([ZipEntry('extra.js', utf8.encode('x'))]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'extra.js',
      );
    });

    test('a hidden file is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry('.DS_Store', [0]),
        ]),
        PackageErrorCode.packageUnexpectedEntry,
        field: '.DS_Store',
      );
    });

    test('an icon not declared in the manifest is unexpected', () async {
      final entries = packageEntries(withIcon: false);
      await expectRejected(
        buildZip([...entries, ZipEntry('icon.png', pngIcon)]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'icon.png',
      );
    });

    test('a directory entry is rejected', () async {
      await expectRejected(
        packageWith([ZipEntry('lib/', const [], method: 0)]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'lib/',
      );
    });

    test('a file with directory attributes is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry('extra', const [], externalAttributes: unixDirectory),
        ]),
        PackageErrorCode.packageUnexpectedEntry,
      );
      await expectRejected(
        packageWith([ZipEntry('extra2', const [], externalAttributes: 0x10)]),
        PackageErrorCode.packageUnexpectedEntry,
      );
    });

    test('too many entries are rejected before they are read', () async {
      await expectRejected(
        packageWith([
          for (var i = 0; i < maxArchiveEntries; i++) ZipEntry('f$i', [i]),
        ]),
        PackageErrorCode.packageUnexpectedEntry,
      );
    });

    test('a missing manifest is unreadable', () async {
      await expectRejected(
        buildZip([ZipEntry('plugin.js', utf8.encode(bundleSource))]),
        PackageErrorCode.packageUnreadable,
        field: 'manifest.json',
      );
    });

    test('a missing bundle is reported by name', () async {
      await expectRejected(
        buildZip(packageEntries().where((e) => e.name != 'plugin.js').toList()),
        PackageErrorCode.packageBundleMissing,
        field: 'plugin.js',
      );
    });

    test('a declared icon missing from the archive is rejected', () async {
      await expectRejected(
        buildZip(packageEntries().where((e) => e.name != 'icon.png').toList()),
        PackageErrorCode.manifestInvalidField,
        field: 'icon.file',
      );
    });

    for (final name in [
      '../plugin.js',
      'dir/plugin.js',
      'plugin.txt',
      'manifest.json',
      'Signature.js',
      '',
      '.plugin.js',
    ]) {
      test('bundle name "$name" in the manifest is refused', () async {
        final bundle = utf8.encode(bundleSource);
        await expectRejected(
          buildZip([
            ZipEntry(
              'manifest.json',
              manifestBytes(bundleName: name, bundle: bundle),
            ),
            ZipEntry('plugin.js', bundle),
          ]),
          name == 'Signature.js'
              ? PackageErrorCode.packageUnexpectedEntry
              : PackageErrorCode.packageBundlePathInvalid,
        );
      });
    }

    test('an icon name that is not .png or .svg is refused', () async {
      final bundle = utf8.encode(bundleSource);
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            manifestBytes(bundle: bundle, iconName: 'icon.gif'),
          ),
          ZipEntry('plugin.js', bundle),
          ZipEntry('icon.gif', [0x47, 0x49, 0x46]),
        ]),
        PackageErrorCode.manifestInvalidField,
        field: 'icon.file',
      );
    });

    test('a manifest without bundle.file is rejected', () async {
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            manifestBytes(overrides: {'bundle': <String, Object?>{}}),
          ),
          ZipEntry('plugin.js', utf8.encode(bundleSource)),
        ]),
        PackageErrorCode.manifestMissingField,
        field: 'bundle.file',
      );
    });

    test('a manifest that is not strict JSON is rejected', () async {
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            utf8.encode('{"bundle": {"file": "a.js",}}'),
          ),
          ZipEntry('a.js', utf8.encode(bundleSource)),
        ]),
        PackageErrorCode.manifestMalformed,
      );
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            utf8.encode('{"id":"a","id":"b","bundle":{"file":"a.js"}}'),
          ),
          ZipEntry('a.js', utf8.encode(bundleSource)),
        ]),
        PackageErrorCode.manifestDuplicateKey,
      );
    });
  });

  group('nested archives, native code and icon content', () {
    final nested = {
      'zip': buildZip([
        ZipEntry('x', const [1]),
      ]),
      'gzip': gzip.encode(utf8.encode('x')),
      'ELF': [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0],
      'Mach-O': [0xCF, 0xFA, 0xED, 0xFE, 7, 0, 0, 1],
      'WebAssembly': [0x00, 0x61, 0x73, 0x6D, 1, 0, 0, 0],
      'tar': [...List<int>.filled(257, 0), ...ascii.encode('ustar'), 0],
    };
    for (final MapEntry(key: kind, value: bytes) in nested.entries) {
      test('a $kind disguised as the bundle is rejected', () async {
        await expectRejected(
          buildZip([
            ZipEntry('manifest.json', manifestBytes(bundle: bytes)),
            ZipEntry('plugin.js', bytes),
          ]),
          PackageErrorCode.packageUnexpectedEntry,
          field: 'plugin.js',
        );
      });
    }

    test('a zip disguised as the signature is rejected', () async {
      final entries = packageEntries(withSignature: false);
      await expectRejected(
        buildZip([...entries, ZipEntry('signature', nested['zip']!)]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'signature',
      );
    });

    test('an icon that is not a PNG is rejected', () async {
      final bundle = utf8.encode(bundleSource);
      final fake = utf8.encode('not an image');
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            manifestBytes(bundle: bundle, iconName: 'icon.png', icon: fake),
          ),
          ZipEntry('plugin.js', bundle),
          ZipEntry('icon.png', fake),
        ]),
        PackageErrorCode.packageUnexpectedEntry,
        field: 'icon.png',
      );
    });

    test('an SVG icon is accepted', () async {
      final bundle = utf8.encode(bundleSource);
      final svg = utf8.encode('\n<svg xmlns="http://www.w3.org/2000/svg"/>');
      final staged = await _box.reader().readBytes(
        buildZip([
          ZipEntry(
            'manifest.json',
            manifestBytes(bundle: bundle, iconName: 'icon.svg', icon: svg),
          ),
          ZipEntry('plugin.js', bundle),
          ZipEntry('icon.svg', svg),
        ]),
      );
      expect(staged.icon!.name, 'icon.svg');
    });
  });

  group('unsafe paths (T16)', () {
    final unsafe = <String, String>{
      'traversal': '../../manifest.json',
      'inner traversal': 'a/../../plugin.js',
      'dot segment': './manifest.json',
      'absolute': '/etc/passwd',
      'backslash': r'..\..\evil.js',
      'drive letter': 'C:evil.js',
      'drive path': 'c:/evil.js',
      'empty segment': 'a//b.js',
      'NUL': 'plugin.js\u0000.png',
      'newline': 'evil\n.js',
      'DEL': 'evil\u007f.js',
      'C1 control': 'evil\u0085.js',
      'bidi override': 'evil\u202Esj.png',
      'zero width': 'plu\u200Bgin.js',
    };
    for (final MapEntry(key: what, value: name) in unsafe.entries) {
      test('$what is rejected', () async {
        await expectRejected(
          packageWith([ZipEntry(name, utf8.encode('x'), flags: 0x0800)]),
          PackageErrorCode.packageUnsafePath,
        );
      });
    }

    test('an empty name is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry('', const [1]),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('an over-long name is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry('a' * 300, const [1]),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('non-ASCII name without the UTF-8 flag is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry('x', const [1], nameBytes: [0x70, 0xE9, 0x2E, 0x6A, 0x73]),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('invalid UTF-8 with the UTF-8 flag is rejected', () async {
      await expectRejected(
        packageWith([
          ZipEntry(
            'x',
            const [1],
            flags: 0x0800,
            nameBytes: [0xC0, 0xAE, 0x2E, 0x2F, 0x61],
          ),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('a symbolic link is rejected', () async {
      await expectRejected(
        buildZip([
          for (final e in packageEntries())
            if (e.name == 'plugin.js')
              ZipEntry(
                'plugin.js',
                utf8.encode('/etc/passwd'),
                externalAttributes: unixSymlink,
              )
            else
              e,
        ]),
        PackageErrorCode.packageUnsafePath,
        field: 'plugin.js',
      );
    });

    test('a symbolic link is rejected whatever "made by" claims', () async {
      await expectRejected(
        packageWith([
          ZipEntry(
            'link',
            utf8.encode('/'),
            externalAttributes: unixSymlink,
            versionMadeBy: 0x0014, // MS-DOS
          ),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('a FIFO and a volume label are rejected', () async {
      await expectRejected(
        packageWith([ZipEntry('fifo', const [], externalAttributes: unixFifo)]),
        PackageErrorCode.packageUnsafePath,
      );
      await expectRejected(
        packageWith([ZipEntry('label', const [], externalAttributes: 0x08)]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('duplicate entry names are rejected', () async {
      await expectRejected(
        packageWith([ZipEntry('plugin.js', utf8.encode('evil()'))]),
        PackageErrorCode.packageUnsafePath,
        field: 'plugin.js',
      );
    });

    test('names differing only by case are rejected', () async {
      await expectRejected(
        packageWith([ZipEntry('Plugin.js', utf8.encode('evil()'))]),
        PackageErrorCode.packageUnsafePath,
        field: 'Plugin.js',
      );
      await expectRejected(
        packageWith([ZipEntry('MANIFEST.JSON', utf8.encode('{}'))]),
        PackageErrorCode.packageUnsafePath,
      );
    });

    test('control characters are escaped in the error field', () async {
      final error = await expectRejected(
        packageWith([
          ZipEntry('a\nb', const [1]),
        ]),
        PackageErrorCode.packageUnsafePath,
      );
      expect(error.field, r'a\u{a}b');
    });
  });

  group('size budget and decompression bombs (T16)', () {
    test('honest headers over 5 MB are refused before any write', () async {
      final big = List<int>.filled(maxPackageBytes + 1, 0x20);
      await expectRejected(
        buildZip([
          ZipEntry('manifest.json', manifestBytes(bundle: big)),
          ZipEntry('plugin.js', big),
        ]),
        PackageErrorCode.packageTooLarge,
      );
      expect(_box.bytesWritten, 0);
    });

    test('a bomb with a lying size is stopped at its declared size', () async {
      // 64 MB of spaces deflates to about 64 KB; the headers claim 1 KB.
      final bomb = List<int>.filled(64 * 1024 * 1024, 0x20);
      final compressed = deflateRaw(bomb);
      expect(compressed.length, lessThan(maxArchiveBytes));
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            bomb,
            compressedData: compressed,
            uncompressedSize: 1024,
            crc: Crc32.of(bomb.sublist(0, 1024)),
          ),
        ),
        PackageErrorCode.packageTooLarge,
        field: 'plugin.js',
      );
      final bundleWrites = _box.writes
          .where((w) => w.$1 == 'plugin.js')
          .fold(0, (s, w) => s + w.$2);
      expect(bundleWrites, lessThanOrEqualTo(1024));
    });

    test('a bomb claiming the whole budget writes at most 5 MB', () async {
      final bomb = List<int>.filled(64 * 1024 * 1024, 0x20);
      final compressed = deflateRaw(bomb);
      const declared = maxPackageBytes - 8192;
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            bomb,
            compressedData: compressed,
            uncompressedSize: declared,
            crc: 0,
          ),
        ),
        PackageErrorCode.packageTooLarge,
      );
      expect(_box.bytesWritten, lessThanOrEqualTo(maxPackageBytes));
      expect(_box.bytesWritten, lessThan(bomb.length));
    });

    test('a manifest bomb is stopped in memory, nothing staged', () async {
      final bomb = List<int>.filled(16 * 1024 * 1024, 0x20);
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            bomb,
            compressedData: deflateRaw(bomb),
            uncompressedSize: 100,
          ),
          ZipEntry('plugin.js', utf8.encode(bundleSource)),
        ]),
        PackageErrorCode.packageTooLarge,
        field: 'manifest.json',
      );
      expect(_box.bytesWritten, 0);
    });

    test('a manifest over 256 KB is refused', () async {
      await expectRejected(
        buildZip([
          ZipEntry('manifest.json', List<int>.filled(maxManifestBytes + 1, 32)),
          ZipEntry('plugin.js', utf8.encode(bundleSource)),
        ]),
        PackageErrorCode.packageTooLarge,
        field: 'manifest.json',
      );
    });

    test('an icon over 256 KB is refused', () async {
      final bundle = utf8.encode(bundleSource);
      final icon = [...pngIcon, ...List<int>.filled(maxIconBytes, 0)];
      await expectRejected(
        buildZip([
          ZipEntry(
            'manifest.json',
            manifestBytes(bundle: bundle, iconName: 'icon.png', icon: icon),
          ),
          ZipEntry('plugin.js', bundle),
          ZipEntry('icon.png', icon),
        ]),
        PackageErrorCode.packageTooLarge,
        field: 'icon.png',
      );
    });

    test('a signature over its limit is refused', () async {
      final entries = packageEntries(withSignature: false);
      await expectRejected(
        buildZip([
          ...entries,
          ZipEntry('signature', List<int>.filled(maxSignatureBytes + 1, 0x41)),
        ]),
        PackageErrorCode.packageTooLarge,
        field: 'signature',
      );
    });

    test('an oversized archive is refused before parsing', () async {
      await expectRejected(
        Uint8List(maxArchiveBytes + 1),
        PackageErrorCode.packageTooLarge,
      );
    });

    test('an oversized stream is cancelled at the limit', () async {
      var cancelled = false;
      var delivered = 0;
      final controller = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      controller.onListen = () async {
        while (!cancelled) {
          controller.add(Uint8List(64 * 1024));
          delivered += 64 * 1024;
          await Future<void>.delayed(Duration.zero);
        }
      };
      await expectLater(
        _box.reader().readStream(controller.stream),
        throwsA(
          isA<PackageException>().having(
            (e) => e.error.code,
            'code',
            PackageErrorCode.packageTooLarge,
          ),
        ),
      );
      expect(cancelled, isTrue);
      await controller.close();
      expect(delivered, lessThan(maxArchiveBytes + 2 * 64 * 1024));
      expect(_box.base.listSync(), isEmpty);
    });
  });

  group('headers that disagree with the data', () {
    test('data shorter than declared is unreadable', () async {
      final bundle = utf8.encode(bundleSource);
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', bundle, uncompressedSize: bundle.length + 10),
        ),
        PackageErrorCode.packageUnreadable,
        field: 'plugin.js',
      );
    });

    test('a CRC mismatch is unreadable', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), crc: 0x12345678),
        ),
        PackageErrorCode.packageUnreadable,
        field: 'plugin.js',
      );
    });

    test('a stored entry with different sizes is unreadable', () async {
      final bundle = utf8.encode(bundleSource);
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            bundle,
            method: 0,
            uncompressedSize: bundle.length - 1,
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('a corrupt deflate stream is unreadable', () async {
      final bundle = utf8.encode(bundleSource);
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            bundle,
            compressedData: List<int>.filled(40, 0xFF),
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    final mismatches = <String, ZipEntry Function(List<int> data)>{
      'name': (d) =>
          ZipEntry('plugin.js', d, localNameBytes: utf8.encode('plugin.jz')),
      'method': (d) => ZipEntry('plugin.js', d, localMethod: 0),
      'flags': (d) => ZipEntry('plugin.js', d, localFlags: 0x0800),
      'CRC': (d) => ZipEntry('plugin.js', d, localCrc: 1),
      'compressed size': (d) =>
          ZipEntry('plugin.js', d, localCompressedSize: 3),
      'uncompressed size': (d) =>
          ZipEntry('plugin.js', d, localUncompressedSize: 1 << 20),
      'version needed': (d) => ZipEntry('plugin.js', d, localVersionNeeded: 10),
    };
    for (final MapEntry(key: field, value: make) in mismatches.entries) {
      test('local header $field differing from the central one', () async {
        await expectRejected(
          packageWithBundle(make(utf8.encode(bundleSource))),
          PackageErrorCode.packageUnreadable,
        );
      });
    }
  });

  group('zip structure', () {
    test('encrypted entries are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), flags: 0x0001),
        ),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            utf8.encode(bundleSource),
            method: 99,
            extra: extraField(0x9901, [2, 0, 0x41, 0x45, 3, 8, 0]),
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('unsupported compression methods are rejected', () async {
      for (final method in [1, 12, 14, 93, 95]) {
        await expectRejected(
          packageWithBundle(
            ZipEntry(
              'plugin.js',
              utf8.encode(bundleSource),
              method: method,
              compressedData: utf8.encode(bundleSource),
            ),
          ),
          PackageErrorCode.packageUnreadable,
        );
      }
    });

    test('data descriptors are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), flags: 0x0008),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('unknown flag bits are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), flags: 0x0010),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('zip64 extra fields and saturated sizes are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            utf8.encode(bundleSource),
            extra: extraField(0x0001, List<int>.filled(16, 0)),
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            utf8.encode(bundleSource),
            uncompressedSize: 0xFFFFFFFF,
            localUncompressedSize: 0xFFFFFFFF,
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        buildZip(packageEntries(), entryCount: 0xFFFF),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('a zip64 end locator is rejected', () async {
      final locator = ByteData(20)..setUint32(0, 0x07064b50, Endian.little);
      await expectRejected(
        buildZip(packageEntries(), beforeEnd: locator.buffer.asUint8List()),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('a version needed above 2.0 is rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), versionNeeded: 45),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('malformed extra fields are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry(
            'plugin.js',
            utf8.encode(bundleSource),
            extra: [0x55, 0x54, 0x09, 0x00, 1],
          ),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('entry and archive comments are rejected', () async {
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), comment: [0x41]),
        ),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        buildZip(packageEntries(), comment: ascii.encode('hi')),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('leading bytes are rejected', () async {
      await expectRejected(
        buildZip(packageEntries(), prefix: ascii.encode('#!/bin/sh\n')),
        PackageErrorCode.packageUnreadable,
      );
    });

    test(
      'leading bytes with offsets relative to the file are rejected',
      () async {
        // Offsets that account for the prefix (a self-extracting stub).
        final entries = packageEntries();
        final plain = buildZip(entries);
        final stub = Uint8List(64);
        await expectRejected(
          Uint8List.fromList([...stub, ...plain]),
          PackageErrorCode.packageUnreadable,
        );
      },
    );

    test('trailing bytes are rejected', () async {
      await expectRejected(
        buildZip(packageEntries(), suffix: [0]),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('a second end record is rejected', () async {
      final archive = buildZip(packageEntries());
      final hidden = buildZip([
        ZipEntry('manifest.json', manifestBytes()),
        ZipEntry('plugin.js', utf8.encode('evil()')),
      ]);
      await expectRejected(
        Uint8List.fromList([...archive, ...hidden]),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        Uint8List.fromList([...hidden, ...archive]),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('an entry hidden from the central directory is rejected', () async {
      await expectRejected(
        buildZip(
          [
            ...packageEntries(),
            ZipEntry('evil.so', const [1, 2]),
          ],
          dropFromCentral: {4},
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('overlapping entries are rejected', () async {
      final entries = packageEntries(withIcon: false, withSignature: false);
      await expectRejected(
        buildZip([
          ...entries,
          ZipEntry('signature', signatureBytes, localOffset: 0),
        ]),
        PackageErrorCode.packageUnreadable,
      );
    });

    test(
      'a central directory offset that does not match is rejected',
      () async {
        final archive = buildZip(packageEntries());
        final cdOffset = ByteData.sublistView(archive)
            .getUint32(archive.length - 6, Endian.little);
        await expectRejected(
          buildZip(packageEntries(), centralOffset: cdOffset - 1),
          PackageErrorCode.packageUnreadable,
        );
        await expectRejected(
          buildZip(packageEntries(), entryCount: 3),
          PackageErrorCode.packageUnreadable,
        );
      },
    );

    test('multi-disk archives are rejected', () async {
      await expectRejected(
        buildZip(packageEntries(), disk: 1),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(
        packageWithBundle(
          ZipEntry('plugin.js', utf8.encode(bundleSource), diskStart: 1),
        ),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('an empty archive and an empty file are unreadable', () async {
      await expectRejected(
        buildZip(const []),
        PackageErrorCode.packageUnreadable,
      );
      await expectRejected(const [], PackageErrorCode.packageUnreadable);
      await expectRejected(
        ascii.encode('not a zip at all, just text'),
        PackageErrorCode.packageUnreadable,
      );
    });

    test('an archive truncated anywhere is unreadable', () async {
      final archive = buildZip(packageEntries());
      final cuts = {
        1,
        10,
        29,
        30,
        archive.length ~/ 3,
        archive.length ~/ 2,
        archive.length - 60,
        archive.length - 23,
        archive.length - 22,
        archive.length - 1,
      };
      for (final cut in cuts) {
        await expectRejected(
          archive.sublist(0, cut),
          PackageErrorCode.packageUnreadable,
        );
      }
    });

    test(
      'random single-byte corruption never escapes as another error',
      () async {
        final archive = buildZip(packageEntries());
        for (var i = 0; i < archive.length; i += 7) {
          final copy = Uint8List.fromList(archive)..[i] ^= 0x5A;
          final before = snapshot(_box.parent);
          try {
            final staged = await _box.reader().readBytes(copy);
            // A flip inside compressed data can still yield a valid package
            // only if every check passes; then it must still be the layout.
            expect(staged.files.length, inInclusiveRange(2, 4));
            await staged.discard();
          } on PackageException {
            expect(_box.base.listSync(), isEmpty);
            expect(snapshot(_box.parent), before);
          }
        }
      },
    );
  });

  group('staging', () {
    test('a missing staging base fails without creating it', () async {
      final reader = ArchiveReader(
        stagingBase: Directory('${tmp.path}/missing'),
      );
      await expectLater(
        reader.readBytes(buildZip(packageEntries())),
        throwsA(isA<FileSystemException>()),
      );
      expect(Directory('${tmp.path}/missing').existsSync(), isFalse);
    });

    test('a traversal entry writes nothing outside staging', () async {
      final target = File('${_box.parent.path}/manifest.json');
      await expectRejected(
        packageWith([ZipEntry('../../manifest.json', utf8.encode('{}'))]),
        PackageErrorCode.packageUnsafePath,
      );
      expect(target.existsSync(), isFalse);
    });
  });
}
