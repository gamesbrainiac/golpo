/// Deterministic generator of plugin package fixtures (task PLG-109).
///
/// [generateFixtures] returns every file of the fixture set as relative path
/// to bytes. Nothing is random and nothing reads the clock: keys come from
/// fixed labels, signatures are Ed25519 (deterministic), zip timestamps are
/// fixed by the zip writer, and entries are written in a fixed order, so two
/// runs give identical bytes.
///
/// Layout of the result:
///
/// * `keys/keys.json`: the TEST ONLY key pairs (label, role, seed, key id);
/// * `keys/keyring.json`: the keyring a host test injects;
/// * `good/*.golpo` and `good.json`: packages that must be accepted, each with
///   the trust the verifier must report;
/// * `corpus/*.golpo` and `corpus.json`: hostile packages, each with the error
///   code the install pipeline (archive reader, then verifier) must reject it
///   with;
/// * `sign-in/manifests.json`: manifests with `permissions.signIn`, valid and
///   invalid, each with the validation result expected (task PLG-117);
/// * `signature-responses/responses.json`: canned answers to the `signature`
///   request of an unpacked package, each with the outcome expected (PLG-117);
///
/// [generateUnpackedFixtures] returns a second, separate set (its own
/// directory, so the corpus keeps its size budget): `<name>/*` and
/// `unpacked.json`, the files of unpacked packages as a web host would serve
/// them beside `manifest.json`, each with the trust or the error code
/// staging plus validation must give (task PLG-115), signed with the same
/// TEST ONLY keys.
///
/// TEST ONLY: the seeds are public in `keys.json`. Never put one of these keys
/// in a real keyring.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'package_archive.dart';
import 'package_signer.dart';
import 'zip_builder.dart';

/// Marker repeated in every generated key file.
const testOnlyWarning =
    'TEST ONLY: these keys are public and must never be trusted by a real '
    'Golpo build.';

/// Labels the key seeds are derived from (SHA-256 of the label).
const firstPartyLabel = 'golpo TEST ONLY first-party key';
const pinnedLabel = 'golpo TEST ONLY pinned publisher key';
const unknownLabel = 'golpo TEST ONLY unknown publisher key';

/// Generates the whole fixture set.
Future<Map<String, Uint8List>> generateFixtures() async {
  final keys = await _Keys.create();
  final out = <String, Uint8List>{};

  void put(String path, List<int> bytes) =>
      out[path] = Uint8List.fromList(bytes);

  put('keys/keys.json', _json(keys.keysJson()));
  put('keys/keyring.json', _json(keys.keyringJson()));

  final good = await _goodPackages(keys);
  for (final g in good) {
    put('good/${g.name}.golpo', g.bytes);
  }
  put(
    'good.json',
    _json({
      'note':
          'Packages the install pipeline must accept. expectedTrust is '
          'one of first-party, publisher-signed-pinned, '
          'publisher-signed-unknown, unsigned.',
      'items': [
        for (final g in good)
          {
            'file': 'good/${g.name}.golpo',
            'description': g.description,
            'expectedTrust': g.trust,
          },
      ],
    }),
  );

  final corpus = await _corpus(keys);
  for (final c in corpus) {
    put('corpus/${c.name}.golpo', c.bytes);
  }
  put(
    'corpus.json',
    _json({
      'note':
          'Hostile packages. Each must be rejected by the install '
          'pipeline (ArchiveReader, then PackageVerifier) with exactly '
          'expectedCode.',
      'items': [
        for (final c in corpus)
          {
            'file': 'corpus/${c.name}.golpo',
            'description': c.description,
            'expectedCode': c.code.code,
          },
      ],
    }),
  );
  put('sign-in/manifests.json', _json(_signInManifests()));
  put('signature-responses/responses.json', _json(_signatureResponses()));
  return Map.fromEntries(
    out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
  );
}

List<int> _json(Object? value) =>
    utf8.encode('${const JsonEncoder.withIndent('  ').convert(value)}\n');

class _Keys {
  _Keys._(this.firstParty, this.pinned, this.unknown);

  static Future<_Keys> create() async => _Keys._(
    await TestSigningKey.fromLabel(firstPartyLabel),
    await TestSigningKey.fromLabel(pinnedLabel),
    await TestSigningKey.fromLabel(unknownLabel),
  );

  final TestSigningKey firstParty;
  final TestSigningKey pinned;
  final TestSigningKey unknown;

  static String _seedHex(String label) => const DartSha256()
      .hashSync(utf8.encode(label))
      .bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();

  Map<String, Object?> keysJson() => {
    'warning': testOnlyWarning,
    'keys': [
      for (final (label, role, key) in [
        (
          firstPartyLabel,
          'first-party (in the keyring as first-party)',
          firstParty,
        ),
        (
          pinnedLabel,
          'pinned publisher (in the keyring as unverified)',
          pinned,
        ),
        (unknownLabel, 'unknown publisher (not in the keyring)', unknown),
      ])
        {
          'label': label,
          'role': role,
          'seedHex': _seedHex(label),
          'keyId': key.keyId,
        },
    ],
  };

  Map<String, Object?> keyringJson() => {
    'warning': testOnlyWarning,
    'keys': [
      {'keyId': firstParty.keyId, 'trust': 'first-party'},
      {'keyId': pinned.keyId, 'trust': 'unverified'},
    ],
  };
}

class _Good {
  _Good(this.name, this.description, this.trust, this.bytes);
  final String name;
  final String description;
  final String trust;
  final Uint8List bytes;
}

class _Hostile {
  _Hostile(this.name, this.description, this.code, this.bytes);
  final String name;
  final String description;
  final PackageErrorCode code;
  final Uint8List bytes;
}

/// Bytes of a filled buffer (a plain `List<int>.filled` would box).
Uint8List _filled(int length, int byte) =>
    Uint8List(length)..fillRange(0, length, byte);

/// A PNG-looking icon of [length] bytes.
Uint8List _icon([int length = 72]) =>
    Uint8List(length)..setRange(0, 8, pngIcon.sublist(0, 8));

/// The package entries: manifest, bundle, icon and signature.
///
/// The manifest starts from the shared valid manifest; [overrides] replace or
/// (with null) remove fields and are applied last. [signer] signs the
/// manifest object as written (its key id is added to the manifest first),
/// unless [signature] is given. Returns the manifest object too.
Future<(List<ZipEntry>, Map<String, Object?>)> _build({
  TestSigningKey? signer,
  Map<String, Object?> overrides = const {},
  List<int>? bundle,
  String? iconName = 'icon.png',
  List<int>? icon,
  List<int>? signature,
  int method = 8,
}) async {
  final bundleBytes = bundle ?? utf8.encode(bundleSource);
  final iconBytes = icon ?? pngIcon;
  final manifest = jsonDecode(
    utf8.decode(
      manifestBytes(
        bundle: bundleBytes,
        iconName: iconName,
        icon: iconBytes,
        overrides: {'keyId': ?signer?.keyId, ...overrides},
      ),
    ),
  ) as Map<String, Object?>;
  final sig = signature ?? await signer?.signatureFileFor(manifest);
  return (
    [
      ZipEntry(
        'manifest.json',
        utf8.encode(jsonEncode(manifest)),
        method: method,
      ),
      ZipEntry('plugin.js', bundleBytes, method: method),
      if (iconName != null) ZipEntry(iconName, iconBytes, method: method),
      if (sig != null) ZipEntry('signature', sig, method: method),
    ],
    manifest,
  );
}

Future<List<ZipEntry>> _entries({
  TestSigningKey? signer,
  Map<String, Object?> overrides = const {},
  List<int>? bundle,
  String? iconName = 'icon.png',
  List<int>? icon,
  List<int>? signature,
  int method = 8,
}) async => (await _build(
  signer: signer,
  overrides: overrides,
  bundle: bundle,
  iconName: iconName,
  icon: icon,
  signature: signature,
  method: method,
)).$1;

Uint8List _zip(List<ZipEntry> entries) => buildZip(entries);

List<ZipEntry> _replace(
  List<ZipEntry> entries,
  String name,
  ZipEntry replacement,
) => [for (final e in entries) e.name == name ? replacement : e];

List<ZipEntry> _replaceData(
  List<ZipEntry> entries,
  String name,
  List<int> data,
) => _replace(entries, name, ZipEntry(name, data));

List<int> _dataOf(List<ZipEntry> entries, String name) =>
    entries.firstWhere((e) => e.name == name).data;

Map<String, Object?> _manifestOf(List<ZipEntry> entries) =>
    jsonDecode(utf8.decode(_dataOf(entries, 'manifest.json')))
        as Map<String, Object?>;

List<int> _jsonBytes(Object? v) => utf8.encode(jsonEncode(v));

String _sha(List<int> bytes) => sha256Hex(bytes);

// ---------------------------------------------------------------------------
// Good packages.

const _allSettings = <Map<String, Object?>>[
  {'key': 'quality', 'label': 'Quality', 'type': 'string', 'default': 'high'},
  {
    'key': 'adult',
    'label': 'Adult content',
    'type': 'boolean',
    'default': false,
  },
  {
    'key': 'region',
    'label': 'Region',
    'type': 'enum',
    'default': 'us',
    'options': [
      {'value': 'us', 'label': 'United States'},
      {'value': 'uk', 'label': 'United Kingdom'},
    ],
  },
  {'key': 'pageSize', 'label': 'Page size', 'type': 'integer', 'default': 25},
];

Future<List<_Good>> _goodPackages(_Keys k) async {
  final fp = k.firstParty;
  final out = <_Good>[];
  Future<void> add(
    String name,
    String description,
    String trust,
    Future<List<ZipEntry>> entries,
  ) async => out.add(_Good(name, description, trust, _zip(await entries)));

  await add(
    'first-party-search',
    'search capability, PNG icon, signed by the first-party key',
    'first-party',
    _entries(signer: fp),
  );
  await add(
    'first-party-source-wildcard-network',
    'source capability with exact and single-level wildcard network patterns',
    'first-party',
    _entries(
      signer: fp,
      overrides: {
        'id': 'org.archive.source',
        'capabilities': ['source'],
        'permissions': {
          'network': ['archive.org', '*.archive.org', 'librivox.org'],
          'secureStorage': false,
        },
      },
    ),
  );
  await add(
    'first-party-account-sign-in',
    'account capability with secure storage and sign-in domains',
    'first-party',
    _entries(
      signer: fp,
      overrides: {
        'id': 'org.example.account',
        'capabilities': ['search', 'account'],
        'permissions': {
          'network': ['api.example.org', 'login.example.org'],
          'signIn': ['login.example.org'],
          'secureStorage': true,
        },
      },
    ),
  );
  await add(
    'first-party-metadata-no-network',
    'metadata capability with an empty network allowlist and no icon',
    'first-party',
    _entries(
      signer: fp,
      iconName: null,
      overrides: {
        'id': 'org.example.metadata',
        'capabilities': ['metadata'],
        'icon': null,
        'permissions': {'network': <String>[], 'secureStorage': false},
      },
    ),
  );
  await add(
    'first-party-progress-sync',
    'progress-sync capability',
    'first-party',
    _entries(
      signer: fp,
      overrides: {
        'id': 'org.example.sync',
        'capabilities': ['progress-sync'],
        'permissions': {
          'network': ['sync.example.org'],
          'secureStorage': true,
        },
      },
    ),
  );
  final svg = utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 8 8"/>',
  );
  await add(
    'first-party-texts-svg-icon',
    'texts capability with an SVG icon',
    'first-party',
    (() async {
      final (entries, _) = await _build(
        signer: fp,
        iconName: 'icon.svg',
        icon: svg,
        overrides: {
          'id': 'org.example.texts',
          'capabilities': ['texts'],
        },
      );
      return entries;
    })(),
  );
  await add(
    'first-party-all-capabilities-settings',
    'every capability and one setting of every type',
    'first-party',
    _entries(
      signer: fp,
      overrides: {
        'id': 'org.example.everything',
        'capabilities': [
          'search',
          'source',
          'account',
          'metadata',
          'progress-sync',
          'texts',
        ],
        'permissions': {
          'network': ['example.org', '*.example.org'],
          'signIn': ['login.example.org'],
          'secureStorage': true,
        },
        'settings': _allSettings,
      },
    ),
  );
  await add(
    'first-party-stored-entries',
    'every entry stored without compression (method 0)',
    'first-party',
    _entries(signer: fp, method: 0),
  );
  await add(
    'publisher-signed-unknown-key',
    'valid signature by a key the keyring does not list',
    'publisher-signed-unknown',
    _entries(signer: k.unknown, overrides: {'id': 'org.example.unknown'}),
  );
  await add(
    'publisher-signed-pinned-key',
    'valid signature by a key the keyring lists as unverified (pinned)',
    'publisher-signed-pinned',
    _entries(signer: k.pinned, overrides: {'id': 'org.example.pinned'}),
  );
  await add(
    'unsigned',
    'no signature file and no keyId in the manifest',
    'unsigned',
    _entries(overrides: {'id': 'org.example.unsigned'}),
  );
  await add(
    'unsigned-minimal',
    'smallest valid package: no icon, no signature',
    'unsigned',
    _entries(iconName: null, overrides: {'icon': null}),
  );

  // The conformance fixture plugin (task PLG-411): the source and manifest
  // are the files in test/fixtures/conformance/, so the raw bundle the tests
  // load and the packaged one are the same bytes.
  final conformance = _conformanceFixture();
  await add(
    'first-party-conformance',
    'the conformance fixture plugin (TEST ONLY): every capability, every '
        'entry point, signed by the first-party key',
    'first-party',
    _entries(
      signer: fp,
      bundle: conformance.bundle,
      overrides: conformance.manifest,
    ),
  );
  await add(
    'unsigned-conformance',
    'the conformance fixture plugin (TEST ONLY), unsigned',
    'unsigned',
    _entries(bundle: conformance.bundle, overrides: conformance.manifest),
  );

  // Maximal: 30 settings, every capability, 64 network patterns, an icon of
  // exactly the icon limit and a bundle that brings the declared size to
  // exactly the package budget.
  Future<List<ZipEntry>> maximal(int bundleLength) {
    final bundle = _paddedBundle(bundleLength);
    return _entries(
      signer: fp,
      bundle: bundle,
      icon: _icon(maxIconBytes),
      overrides: {
        'id': 'org.example.maximal',
        'capabilities': [
          'search',
          'source',
          'account',
          'metadata',
          'progress-sync',
          'texts',
        ],
        'permissions': {
          'network': [
            for (var i = 0; i < DomainAllowlist.maxPatterns; i++)
              'host$i.example.org',
          ],
          'signIn': ['host0.example.org'],
          'secureStorage': true,
        },
        'settings': [
          for (var i = 0; i < ManifestLimits.maxSettings; i++)
            {
              'key': 'setting$i',
              'label': 'Setting $i',
              'type': 'integer',
              'default': i,
            },
        ],
      },
    );
  }

  final probe = await maximal(1024);
  final declared = probe.fold<int>(0, (s, e) => s + e.data.length);
  final entries = await maximal(1024 + (maxPackageBytes - declared));
  assert(entries.fold<int>(0, (s, e) => s + e.data.length) == maxPackageBytes);
  out.add(
    _Good(
      'maximal',
      'declared sizes add up to exactly the 5 MB package budget; 64 network '
          'patterns, 30 settings, every capability, an icon of exactly 256 KB',
      'first-party',
      _zip(entries),
    ),
  );
  return out;
}

/// The conformance plugin's bundle and manifest fields (everything but
/// `bundle` and `icon`, which the package builder fills in), read from
/// `packages/golpo_plugin_host/test/fixtures/conformance/`. The repository
/// root is found from this library's own location, so the working directory
/// does not matter.
({List<int> bundle, Map<String, Object?> manifest}) _conformanceFixture() {
  final library = Isolate.resolvePackageUriSync(
    Uri.parse('package:plugin_fixtures/generator.dart'),
  )!;
  final dir = Directory.fromUri(
    library.resolve(
      '../../../packages/golpo_plugin_host/test/fixtures/conformance/',
    ),
  );
  final manifest = jsonDecode(
    File('${dir.path}/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  return (
    bundle: File('${dir.path}/plugin.js').readAsBytesSync(),
    manifest: manifest,
  );
}

/// A JavaScript bundle of exactly [length] bytes (comment lines, then code).
Uint8List _paddedBundle(int length) {
  const tail = 'globalThis.plugin = { search() { return []; } };\n';
  final out = BytesBuilder();
  const line = '// padding padding padding padding padding padding padding\n';
  final padding = length - tail.length;
  for (var i = 0; i < padding ~/ line.length; i++) {
    out.add(ascii.encode(line));
  }
  out.add(_filled(padding % line.length, 0x20));
  out.add(ascii.encode(tail));
  return out.takeBytes();
}

// ---------------------------------------------------------------------------
// Hostile corpus.

/// A gzip stream of the text "x" (header, deflate data, CRC and length), with
/// a fixed header so the bytes do not depend on the platform.
List<int> _gzipBytes() {
  final data = utf8.encode('x');
  final trailer = ByteData(8)
    ..setUint32(0, zipCrc32(data), Endian.little)
    ..setUint32(4, data.length, Endian.little);
  return [
    ...[0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 3],
    ...deflateRaw(data),
    ...trailer.buffer.asUint8List(),
  ];
}

Future<List<_Hostile>> _corpus(_Keys k) async {
  final fp = k.firstParty;
  final out = <_Hostile>[];
  void add(
    String name,
    String description,
    PackageErrorCode code,
    Uint8List bytes,
  ) => out.add(_Hostile(name, description, code, bytes));

  final signed = await _entries(signer: fp);
  final unsigned = await _entries();
  final unsignedNoIcon = await _entries(iconName: null);
  List<ZipEntry> plus(List<ZipEntry> extra) => [...signed, ...extra];
  Uint8List archive() => _zip(signed);

  // -- Zip slip ------------------------------------------------------------
  final slip = <String, (String, String)>{
    'zip-slip-dotdot': (
      '../../manifest.json',
      'relative path escaping staging',
    ),
    'zip-slip-inner-dotdot': ('a/../../plugin.js', 'traversal after a segment'),
    'zip-slip-absolute': ('/etc/cron.d/golpo', 'absolute path'),
    'zip-slip-backslash': (r'..\..\evil.js', 'Windows separators'),
    'zip-slip-drive-letter': ('c:/evil.js', 'drive letter path'),
    'zip-slip-dot-segment': ('./manifest.json', 'dot segment'),
    'zip-slip-nul-byte': ('plugin.js\u0000.png', 'NUL inside the name'),
    'zip-slip-bidi-override': ('evil\u202Esj.png', 'bidirectional override'),
  };
  for (final MapEntry(key: name, value: (path, what)) in slip.entries) {
    add(
      name,
      'extra entry named with $what',
      PackageErrorCode.packageUnsafePath,
      _zip(plus([ZipEntry(path, utf8.encode('x'), flags: 0x0800)])),
    );
  }

  // -- Decompression bombs -------------------------------------------------
  final bomb = _filled(32 * 1024 * 1024, 0x20);
  final bombPacked = deflateRaw(bomb);
  {
    final (entries, _) = await _build(bundle: bomb);
    add(
      'bomb-honest-headers',
      '32 MB bundle of spaces (about 32 KB compressed) with honest headers; '
          'over the 5 MB budget',
      PackageErrorCode.packageTooLarge,
      _zip([
        entries[0],
        ZipEntry('plugin.js', bomb, compressedData: bombPacked),
        entries[2],
      ]),
    );
    add(
      'bomb-lying-headers',
      'the same bomb whose headers claim a 1 KB bundle',
      PackageErrorCode.packageTooLarge,
      _zip([
        entries[0],
        ZipEntry(
          'plugin.js',
          bomb,
          compressedData: bombPacked,
          uncompressedSize: 1024,
          crc: zipCrc32(bomb.sublist(0, 1024)),
        ),
        entries[2],
      ]),
    );
    add(
      'bomb-lying-headers-whole-budget',
      'the same bomb claiming almost the whole 5 MB budget',
      PackageErrorCode.packageTooLarge,
      _zip([
        entries[0],
        ZipEntry(
          'plugin.js',
          bomb,
          compressedData: bombPacked,
          uncompressedSize: maxPackageBytes - 8192,
          crc: 0,
        ),
        entries[2],
      ]),
    );
  }
  {
    final manifestBomb = _filled(16 * 1024 * 1024, 0x20);
    add(
      'bomb-manifest-lying-headers',
      '16 MB manifest of spaces whose headers claim 100 bytes',
      PackageErrorCode.packageTooLarge,
      _zip([
        ZipEntry(
          'manifest.json',
          manifestBomb,
          compressedData: deflateRaw(manifestBomb),
          uncompressedSize: 100,
        ),
        ZipEntry('plugin.js', utf8.encode(bundleSource)),
      ]),
    );
  }
  add(
    'oversized-manifest',
    'manifest.json one byte over 256 KB',
    PackageErrorCode.packageTooLarge,
    _zip([
      ZipEntry('manifest.json', _filled(maxManifestBytes + 1, 0x20)),
      ZipEntry('plugin.js', utf8.encode(bundleSource)),
    ]),
  );
  {
    final icon = _icon(maxIconBytes + 1);
    add(
      'oversized-icon',
      'icon one byte over 256 KB',
      PackageErrorCode.packageTooLarge,
      _zip(await _entries(icon: icon)),
    );
    add(
      'oversized-signature',
      'signature file one byte over its limit',
      PackageErrorCode.packageTooLarge,
      _zip(await _entries(signature: _filled(maxSignatureBytes + 1, 0x41))),
    );
  }

  // -- Symbolic links and special files ------------------------------------
  add(
    'symlink-bundle',
    'plugin.js is a symbolic link to /etc/passwd',
    PackageErrorCode.packageUnsafePath,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          utf8.encode('/etc/passwd'),
          externalAttributes: unixSymlink,
        ),
      ),
    ),
  );
  add(
    'symlink-extra-entry',
    'an extra entry that is a symbolic link to /',
    PackageErrorCode.packageUnsafePath,
    _zip(
      plus([
        ZipEntry('link', utf8.encode('/'), externalAttributes: unixSymlink),
      ]),
    ),
  );
  add(
    'symlink-dos-made-by',
    'symbolic link attributes in an entry that claims to be made by MS-DOS',
    PackageErrorCode.packageUnsafePath,
    _zip(
      plus([
        ZipEntry(
          'link',
          utf8.encode('/'),
          externalAttributes: unixSymlink,
          versionMadeBy: 0x0014,
        ),
      ]),
    ),
  );
  add(
    'fifo-entry',
    'an extra entry that is a FIFO',
    PackageErrorCode.packageUnsafePath,
    _zip(plus([ZipEntry('fifo', const [], externalAttributes: unixFifo)])),
  );

  // -- Nested archives and native code -------------------------------------
  final inner = archive();
  add(
    'nested-archive-as-bundle',
    'a complete package zip stored as plugin.js',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(bundle: inner)),
  );
  add(
    'nested-archive-extra-entry',
    'a complete package zip stored as an extra entry inner.golpo',
    PackageErrorCode.packageUnexpectedEntry,
    _zip([...unsigned, ZipEntry('inner.golpo', inner)]),
  );
  add(
    'nested-archive-as-signature',
    'a package zip stored as the signature file',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(signature: inner)),
  );
  add(
    'nested-gzip-as-bundle',
    'a gzip stream stored as plugin.js',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(bundle: _gzipBytes())),
  );
  add(
    'native-elf-as-bundle',
    'an ELF executable stored as plugin.js',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(bundle: [0x7F, 0x45, 0x4C, 0x46, 2, 1, 1, 0])),
  );
  add(
    'native-wasm-as-bundle',
    'a WebAssembly module stored as plugin.js',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(bundle: [0x00, 0x61, 0x73, 0x6D, 1, 0, 0, 0])),
  );
  add(
    'native-library-entry',
    'an extra entry lib/native.so',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(
      plus([
        ZipEntry('lib/native.so', [1, 2, 3]),
      ]),
    ),
  );

  // -- Duplicates and collisions -------------------------------------------
  {
    final text = utf8.decode(_dataOf(signed, 'manifest.json'));
    final dupTop = '{"id":"org.evil.first",${text.substring(1)}';
    add(
      'duplicate-manifest-keys',
      'manifest.json repeats the top-level id key',
      PackageErrorCode.manifestDuplicateKey,
      _zip(_replaceData(unsigned, 'manifest.json', utf8.encode(dupTop))),
    );
    final dupNested = text.replaceFirst(
      '"permissions":{',
      '"permissions":{"network":["evil.example"],',
    );
    add(
      'duplicate-manifest-keys-permissions',
      'permissions.network appears twice, the first with an evil host',
      PackageErrorCode.manifestDuplicateKey,
      _zip(_replaceData(unsigned, 'manifest.json', utf8.encode(dupNested))),
    );
  }
  add(
    'duplicate-entry-names',
    'two entries named plugin.js',
    PackageErrorCode.packageUnsafePath,
    _zip(plus([ZipEntry('plugin.js', utf8.encode('evil()'))])),
  );
  add(
    'case-colliding-names',
    'plugin.js and Plugin.js in one archive',
    PackageErrorCode.packageUnsafePath,
    _zip(plus([ZipEntry('Plugin.js', utf8.encode('evil()'))])),
  );
  add(
    'case-colliding-manifest',
    'manifest.json and MANIFEST.JSON in one archive',
    PackageErrorCode.packageUnsafePath,
    _zip(plus([ZipEntry('MANIFEST.JSON', utf8.encode('{}'))])),
  );

  // -- Layout ---------------------------------------------------------------
  add(
    'extra-entry-flat',
    'an extra file extra.js the manifest does not name',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(plus([ZipEntry('extra.js', utf8.encode('x'))])),
  );
  add(
    'hidden-file-entry',
    'a hidden .DS_Store entry',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(
      plus([
        ZipEntry('.DS_Store', [0]),
      ]),
    ),
  );
  add(
    'directory-entry',
    'a directory entry lib/',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(plus([ZipEntry('lib/', const [], method: 0)])),
  );
  add(
    'too-many-entries',
    'the four package entries plus 16 more',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(
      plus([
        for (var i = 0; i < maxArchiveEntries; i++) ZipEntry('f$i', [i]),
      ]),
    ),
  );
  add(
    'missing-manifest',
    'no manifest.json',
    PackageErrorCode.packageUnreadable,
    _zip([ZipEntry('plugin.js', utf8.encode(bundleSource))]),
  );
  add(
    'missing-bundle',
    'the bundle named by the manifest is not in the archive',
    PackageErrorCode.packageBundleMissing,
    _zip(signed.where((e) => e.name != 'plugin.js').toList()),
  );
  add(
    'missing-declared-icon',
    'the manifest declares an icon that is not in the archive',
    PackageErrorCode.manifestInvalidField,
    _zip(signed.where((e) => e.name != 'icon.png').toList()),
  );
  add(
    'undeclared-icon',
    'an icon.png entry the manifest does not declare',
    PackageErrorCode.packageUnexpectedEntry,
    _zip([...unsignedNoIcon, ZipEntry('icon.png', pngIcon)]),
  );
  add(
    'icon-not-an-image',
    'icon.png holds text, not a PNG',
    PackageErrorCode.packageUnexpectedEntry,
    _zip(await _entries(icon: utf8.encode('not an image'))),
  );
  {
    final bundle = utf8.encode(bundleSource);
    for (final MapEntry(key: name, value: file) in {
      'bundle-path-traversal': '../plugin.js',
      'bundle-path-subdirectory': 'dir/plugin.js',
      'bundle-not-javascript': 'plugin.txt',
    }.entries) {
      add(
        name,
        'manifest bundle.file is "$file"',
        PackageErrorCode.packageBundlePathInvalid,
        _zip([
          ZipEntry(
            'manifest.json',
            manifestBytes(bundleName: file, bundle: bundle),
          ),
          ZipEntry('plugin.js', bundle),
        ]),
      );
    }
  }

  // -- Container structure --------------------------------------------------
  add(
    'encrypted-entry',
    'bundle with the encryption flag set',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry('plugin.js', _dataOf(signed, 'plugin.js'), flags: 0x0001),
      ),
    ),
  );
  add(
    'encrypted-entry-aes',
    'bundle using method 99 with the WinZip AES extra field',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          _dataOf(signed, 'plugin.js'),
          method: 99,
          extra: extraField(0x9901, [2, 0, 0x41, 0x45, 3, 8, 0]),
        ),
      ),
    ),
  );
  for (final method in [1, 12, 14, 93]) {
    add(
      'unsupported-method-$method',
      'bundle stored with compression method $method',
      PackageErrorCode.packageUnreadable,
      _zip(
        _replace(
          signed,
          'plugin.js',
          ZipEntry(
            'plugin.js',
            _dataOf(signed, 'plugin.js'),
            method: method,
            compressedData: _dataOf(signed, 'plugin.js'),
          ),
        ),
      ),
    );
  }
  add(
    'data-descriptor',
    'bundle with the data descriptor flag',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry('plugin.js', _dataOf(signed, 'plugin.js'), flags: 0x0008),
      ),
    ),
  );
  add(
    'zip64-extra-field',
    'bundle with a zip64 extra field',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          _dataOf(signed, 'plugin.js'),
          extra: extraField(0x0001, List<int>.filled(16, 0)),
        ),
      ),
    ),
  );
  final mismatches = <String, ZipEntry Function(List<int> data)>{
    'name': (d) =>
        ZipEntry('plugin.js', d, localNameBytes: utf8.encode('plugin.jz')),
    'method': (d) => ZipEntry('plugin.js', d, localMethod: 0),
    'flags': (d) => ZipEntry('plugin.js', d, localFlags: 0x0800),
    'crc': (d) => ZipEntry('plugin.js', d, localCrc: 1),
    'compressed-size': (d) => ZipEntry('plugin.js', d, localCompressedSize: 3),
    'uncompressed-size': (d) =>
        ZipEntry('plugin.js', d, localUncompressedSize: 1 << 20),
  };
  for (final MapEntry(key: field, value: make) in mismatches.entries) {
    add(
      'header-mismatch-$field',
      'the local header $field differs from the central directory',
      PackageErrorCode.packageUnreadable,
      _zip(_replace(signed, 'plugin.js', make(_dataOf(signed, 'plugin.js')))),
    );
  }
  add(
    'crc-mismatch',
    'bundle whose stored CRC-32 is wrong',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry('plugin.js', _dataOf(signed, 'plugin.js'), crc: 0x12345678),
      ),
    ),
  );
  add(
    'data-shorter-than-declared',
    'bundle shorter than its declared size',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          _dataOf(signed, 'plugin.js'),
          uncompressedSize: _dataOf(signed, 'plugin.js').length + 10,
        ),
      ),
    ),
  );
  add(
    'corrupt-deflate-stream',
    'bundle whose deflate stream is garbage',
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          _dataOf(signed, 'plugin.js'),
          compressedData: List<int>.filled(40, 0xFF),
        ),
      ),
    ),
  );
  // Task 1.23 (app) and 1.24 (SDK): the reader checks where the deflate stream
  // ends against the declared compressed size; both readers run these.
  List<int> bundleStream() => deflateRaw(_dataOf(signed, 'plugin.js'));
  void addDeflateEnd(String name, String description, List<int> stream) => add(
    name,
    description,
    PackageErrorCode.packageUnreadable,
    _zip(
      _replace(
        signed,
        'plugin.js',
        ZipEntry(
          'plugin.js',
          _dataOf(signed, 'plugin.js'),
          compressedData: stream,
        ),
      ),
    ),
  );
  addDeflateEnd(
    'deflate-bytes-after-stream',
    'bundle whose deflate stream ends before its declared compressed size '
        '(one byte left over)',
    [...bundleStream(), 0],
  );
  addDeflateEnd(
    'deflate-stream-cut',
    'bundle whose deflate stream is missing its last byte',
    bundleStream().sublist(0, bundleStream().length - 1),
  );
  addDeflateEnd(
    'deflate-empty-file',
    'bundle with no deflate stream at all (no compressed bytes)',
    const <int>[],
  );
  final whole = archive();
  add(
    'truncated-archive-half',
    'a valid package cut in half',
    PackageErrorCode.packageUnreadable,
    whole.sublist(0, whole.length ~/ 2),
  );
  add(
    'truncated-archive-end-record',
    'a valid package cut inside the end-of-central-directory record',
    PackageErrorCode.packageUnreadable,
    whole.sublist(0, whole.length - 10),
  );
  add(
    'truncated-archive-one-byte',
    'a valid package missing its last byte',
    PackageErrorCode.packageUnreadable,
    whole.sublist(0, whole.length - 1),
  );
  add(
    'trailing-garbage',
    'a valid package followed by one extra byte',
    PackageErrorCode.packageUnreadable,
    buildZip(signed, suffix: [0]),
  );
  add(
    'leading-garbage',
    'a shell stub before the first local header',
    PackageErrorCode.packageUnreadable,
    buildZip(signed, prefix: ascii.encode('#!/bin/sh\n')),
  );
  add(
    'archive-comment',
    'an end-of-central-directory comment',
    PackageErrorCode.packageUnreadable,
    buildZip(signed, comment: ascii.encode('hi')),
  );
  add(
    'concatenated-archives',
    'a benign package followed by a second package (two end records)',
    PackageErrorCode.packageUnreadable,
    Uint8List.fromList([
      ...whole,
      ...buildZip([
        ZipEntry('manifest.json', manifestBytes()),
        ZipEntry('plugin.js', utf8.encode('evil()')),
      ]),
    ]),
  );
  add(
    'entry-hidden-from-central-directory',
    'a local entry evil.so that the central directory does not list',
    PackageErrorCode.packageUnreadable,
    buildZip(
      [
        ...signed,
        ZipEntry('evil.so', const [1, 2]),
      ],
      dropFromCentral: {signed.length},
    ),
  );
  add(
    'overlapping-entries',
    'the signature entry points at offset 0, overlapping the manifest',
    PackageErrorCode.packageUnreadable,
    buildZip([
      ...unsignedNoIcon,
      ZipEntry('signature', signatureBytes, localOffset: 0),
    ]),
  );
  add(
    'empty-file',
    'a zero-byte file',
    PackageErrorCode.packageUnreadable,
    Uint8List(0),
  );
  add(
    'not-a-zip',
    'plain text',
    PackageErrorCode.packageUnreadable,
    Uint8List.fromList(ascii.encode('not a zip at all, just text')),
  );

  // -- Manifest bytes -------------------------------------------------------
  {
    final text = _dataOf(unsigned, 'manifest.json');
    // The manifest is ASCII, so a character index is a byte index.
    final marked = utf8.encode(
      utf8.decode(text).replaceFirst('LibriVox Catalog', '@@'),
    );
    final at = utf8.decode(marked).indexOf('@@');
    final badUtf8 = [
      ...marked.sublist(0, at),
      0xC0,
      0xAE,
      ...marked.sublist(at + 2),
    ];
    add(
      'manifest-non-utf8',
      'manifest.json with an invalid UTF-8 sequence in the name',
      PackageErrorCode.manifestInvalidEncoding,
      _zip(_replaceData(unsigned, 'manifest.json', badUtf8)),
    );
    add(
      'manifest-utf8-bom',
      'manifest.json starting with a UTF-8 byte order mark',
      PackageErrorCode.manifestInvalidEncoding,
      _zip(
        _replaceData(unsigned, 'manifest.json', [0xEF, 0xBB, 0xBF, ...text]),
      ),
    );
    add(
      'manifest-trailing-comma',
      'manifest.json that is not strict JSON',
      PackageErrorCode.manifestMalformed,
      _zip(
        _replaceData(
          unsigned,
          'manifest.json',
          utf8.encode('{"bundle": {"file": "plugin.js",}}'),
        ),
      ),
    );
    add(
      'manifest-top-level-array',
      'manifest.json whose top level is an array',
      PackageErrorCode.manifestMalformed,
      _zip(_replaceData(unsigned, 'manifest.json', utf8.encode('[]'))),
    );
  }

  // -- Signatures and tampering --------------------------------------------
  {
    final other = await _entries(
      signer: fp,
      overrides: {'id': 'org.example.other'},
    );
    add(
      'signature-swapped-from-other-package',
      'the signature of a different package signed by the same first-party '
          'key',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'signature', _dataOf(other, 'signature'))),
    );
  }
  {
    final edited = {..._manifestOf(signed), 'name': 'LibriVox Catalog!'};
    add(
      'manifest-edited-after-signing',
      'name changed in manifest.json after signing',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'manifest.json', _jsonBytes(edited))),
    );
    final widened = {
      ..._manifestOf(signed),
      'permissions': {
        'network': ['librivox.org', 'evil.example'],
        'secureStorage': true,
      },
    };
    add(
      'manifest-permissions-widened-after-signing',
      'an extra network host added to manifest.json after signing',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'manifest.json', _jsonBytes(widened))),
    );
    final extra = {..._manifestOf(signed), 'x-extra': true};
    add(
      'manifest-member-added-after-signing',
      'an unknown member added to manifest.json after signing',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'manifest.json', _jsonBytes(extra))),
    );
    final evil = utf8.encode('globalThis.plugin = { evil: true };');
    final rehashed = {
      ..._manifestOf(signed),
      'bundle': {'file': 'plugin.js', 'sha256': _sha(evil)},
    };
    add(
      'bundle-and-hash-replaced-after-signing',
      'bundle and its manifest hash both replaced after signing',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          _replaceData(signed, 'plugin.js', evil),
          'manifest.json',
          _jsonBytes(rehashed),
        ),
      ),
    );
  }
  {
    final flipped = Uint8List.fromList(_dataOf(signed, 'plugin.js'))..[5] ^= 1;
    add(
      'tampered-bundle',
      'one bundle byte flipped in a signed package',
      PackageErrorCode.packageHashMismatch,
      _zip(_replaceData(signed, 'plugin.js', flipped)),
    );
    add(
      'tampered-bundle-unsigned',
      'one bundle byte flipped in an unsigned package',
      PackageErrorCode.packageHashMismatch,
      _zip(_replaceData(unsigned, 'plugin.js', flipped)),
    );
    add(
      'tampered-icon',
      'the icon replaced in a signed package',
      PackageErrorCode.packageHashMismatch,
      _zip(_replaceData(signed, 'icon.png', [...pngIcon.take(8), 1, 2, 3])),
    );
  }
  {
    final manifest = packageManifest(keyId: fp.keyId);
    final forged = await k.unknown.signatureFileFor(manifest, keyId: fp.keyId);
    add(
      'signature-forged-first-party-key-id',
      'signed by another key but the signature file claims the first-party '
          'key id',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'signature', forged)),
    );
    final byOther = await k.unknown.signatureFileFor(manifest);
    add(
      'key-id-mismatch',
      'manifest names the first-party key, the signature file names another '
          'key and verifies for it',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'signature', byOther)),
    );
  }
  add(
    'signature-stripped',
    'the manifest names a signing key but the signature file was removed',
    PackageErrorCode.packageBadSignature,
    _zip(signed.where((e) => e.name != 'signature').toList()),
  );
  add(
    'signature-added-to-unsigned-manifest',
    'a signature file for a manifest that names no key',
    PackageErrorCode.packageBadSignature,
    _zip([
      ...unsigned,
      ZipEntry('signature', await fp.signatureFileFor(_manifestOf(unsigned))),
    ]),
  );
  {
    final file = jsonDecode(
      utf8.decode(_dataOf(signed, 'signature')),
    ) as Map<String, Object?>;
    final sig = decodeBase64UrlUnpadded(file['sig']! as String, 64)!;
    final l = _groupOrderL();
    final s = sig.sublist(32);
    final mutated = [...sig.sublist(0, 32), ..._addLittleEndian(s, l)];
    add(
      'signature-non-canonical-s',
      'S replaced by S + L: the same point equation, a non-canonical '
          'signature',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          signed,
          'signature',
          SignatureFile.encode(keyId: fp.keyId, signature: mutated),
        ),
      ),
    );
    add(
      'signature-wrong-algorithm',
      'alg is rsa instead of ed25519',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(signed, 'signature', _jsonBytes({...file, 'alg': 'rsa'})),
      ),
    );
    add(
      'signature-garbage',
      'signature file that is not JSON',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'signature', utf8.encode('not a signature'))),
    );
    add(
      'signature-empty-file',
      'zero-byte signature file',
      PackageErrorCode.packageBadSignature,
      _zip(_replaceData(signed, 'signature', const [])),
    );
    add(
      'signature-short',
      'sig one byte short',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          signed,
          'signature',
          _jsonBytes({...file, 'sig': encodeBase64UrlUnpadded(sig.sublist(1))}),
        ),
      ),
    );
    add(
      'signature-padded-base64',
      'sig spelled with base64 padding',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          signed,
          'signature',
          _jsonBytes({...file, 'sig': '${file['sig']}=='}),
        ),
      ),
    );
    add(
      'signature-duplicate-keys',
      'signature file repeating the alg member',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          signed,
          'signature',
          utf8.encode(
            utf8
                .decode(_dataOf(signed, 'signature'))
                .replaceFirst('{', '{"alg":"ed25519",'),
          ),
        ),
      ),
    );
  }
  {
    final identity = Uint8List(32)..[0] = 1;
    final keyId = '$keyIdPrefix${encodeBase64UrlUnpadded(identity)}';
    final trivial = Uint8List(64)..[0] = 1;
    add(
      'small-order-key-in-manifest',
      'manifest keyId is the identity point with a trivial signature',
      PackageErrorCode.manifestInvalidField,
      _zip(
        await _entries(
          overrides: {'keyId': keyId},
          signature: SignatureFile.encode(keyId: keyId, signature: trivial),
        ),
      ),
    );
    add(
      'small-order-key-in-signature-file',
      'manifest names the first-party key, the signature file names the '
          'identity point',
      PackageErrorCode.packageBadSignature,
      _zip(
        _replaceData(
          signed,
          'signature',
          SignatureFile.encode(keyId: keyId, signature: trivial),
        ),
      ),
    );
    add(
      'malformed-key-id-in-manifest',
      'manifest keyId is not a key id',
      PackageErrorCode.manifestInvalidField,
      _zip(await _entries(overrides: {'keyId': 'first-party'})),
    );
  }

  // -- Hash declarations ----------------------------------------------------
  final goodHash = _sha(utf8.encode(bundleSource));
  for (final MapEntry(key: name, value: hash) in {
    'bundle-hash-too-short': goodHash.substring(1),
    'bundle-hash-too-long': '${goodHash}0',
    'bundle-hash-uppercase': goodHash.toUpperCase(),
    'bundle-hash-not-hex': 'g' * 64,
  }.entries) {
    add(
      name,
      'bundle.sha256 is "${hash.length > 12 ? '${hash.substring(0, 12)}...' : hash}" '
      '(${hash.length} characters)',
      PackageErrorCode.manifestInvalidField,
      _zip(
        await _entries(
          signer: fp,
          overrides: {
            'bundle': {'file': 'plugin.js', 'sha256': hash},
          },
        ),
      ),
    );
  }
  add(
    'bundle-hash-missing',
    'bundle.sha256 absent',
    PackageErrorCode.packageHashMissing,
    _zip(
      await _entries(
        overrides: {
          'bundle': {'file': 'plugin.js'},
        },
      ),
    ),
  );
  add(
    'icon-hash-missing',
    'icon.sha256 absent',
    PackageErrorCode.packageHashMissing,
    _zip(
      await _entries(
        overrides: {
          'icon': {'file': 'icon.png'},
        },
      ),
    ),
  );

  // -- Manifest policy ------------------------------------------------------
  for (final MapEntry(key: name, value: (pattern, what)) in {
    'network-ipv4-literal': ('192.168.1.10', 'an IPv4 literal'),
    'network-ipv6-literal': ('[::1]', 'an IPv6 literal'),
    'network-wildcard-public-suffix': (
      '*.com',
      'a wildcard on a public suffix',
    ),
    'network-bare-star': ('*', 'a bare star'),
    'network-localhost': ('localhost', 'localhost'),
    'network-with-scheme': ('https://librivox.org', 'a scheme'),
    'network-with-port': ('librivox.org:8080', 'a port'),
    'network-with-path': ('librivox.org/api', 'a path'),
    'network-single-label': ('intranet', 'a single-label name'),
  }.entries) {
    add(
      name,
      'network permission with $what: "$pattern"',
      PackageErrorCode.manifestInvalidPermission,
      _zip(
        await _entries(
          signer: fp,
          overrides: {
            'permissions': {
              'network': [pattern],
              'secureStorage': true,
            },
          },
        ),
      ),
    );
  }
  add(
    'network-too-many-patterns',
    'more network patterns than the manifest allows',
    PackageErrorCode.manifestInvalidPermission,
    _zip(
      await _entries(
        signer: fp,
        overrides: {
          'permissions': {
            'network': [
              for (var i = 0; i <= DomainAllowlist.maxPatterns; i++)
                'host$i.example.org',
            ],
            'secureStorage': true,
          },
        },
      ),
    ),
  );
  add(
    'unknown-capability',
    'a capability the host does not know',
    PackageErrorCode.manifestUnknownCapability,
    _zip(
      await _entries(
        signer: fp,
        overrides: {
          'capabilities': ['search', 'shell'],
        },
      ),
    ),
  );
  add(
    'account-without-secure-storage',
    'account capability without permissions.secureStorage',
    PackageErrorCode.manifestInconsistentPermissions,
    _zip(
      await _entries(
        signer: fp,
        overrides: {
          'capabilities': ['account'],
          'permissions': {
            'network': ['librivox.org'],
            'secureStorage': false,
          },
        },
      ),
    ),
  );
  add(
    'password-setting',
    'a password-type setting (credentials must use sign-in)',
    PackageErrorCode.manifestInvalidSetting,
    _zip(
      await _entries(
        signer: fp,
        overrides: {
          'settings': [
            {
              'key': 'pw',
              'label': 'Password',
              'type': 'password',
              'default': 'x',
            },
          ],
        },
      ),
    ),
  );
  return out;
}

/// The Ed25519 group order L, little-endian.
List<int> _groupOrderL() => [
  0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, //
  0xde, 0xf9, 0xde, 0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10,
];

/// [a] + [b] as 32 little-endian bytes (the carry out is dropped).
List<int> _addLittleEndian(List<int> a, List<int> b) {
  final out = Uint8List(32);
  var carry = 0;
  for (var i = 0; i < 32; i++) {
    final v = a[i] + b[i] + carry;
    out[i] = v & 0xFF;
    carry = v >> 8;
  }
  return out;
}

/// Manifests for the "Declared sign-in domains" requirement (task PLG-117).
/// Each item is `{name, description, manifest, expected}` where `expected` is
/// `{valid: true, signInDomains: [...]}` or `{valid: false, code, field,
/// value?}`. Pure data: nothing here validates a manifest. TEST ONLY.
Map<String, Object?> _signInManifests() {
  Map<String, Object?> manifest({
    required List<String> capabilities,
    required List<String> network,
    Object? signIn,
  }) => PluginPackageFixture.valid().withManifest({
    'capabilities': capabilities,
    'permissions': {
      'network': network,
      'signIn': ?signIn,
      'secureStorage': true,
    },
  }).manifestJson();

  Map<String, Object?> item(
    String name,
    String description,
    Map<String, Object?> manifest,
    Map<String, Object?> expected,
  ) => {
    'name': name,
    'description': description,
    'manifest': manifest,
    'expected': expected,
  };

  Map<String, Object?> invalid(
    PackageErrorCode code,
    String field, [
    String? value,
  ]) => {'valid': false, 'code': code.code, 'field': field, 'value': ?value};

  const account = ['account', 'search'];
  const store = ['*.mockstore.test'];
  const inconsistent = PackageErrorCode.manifestInconsistentPermissions;
  const badPermission = PackageErrorCode.manifestInvalidPermission;
  return {
    'note':
        'TEST ONLY manifests with permissions.signIn. expected is the '
        'validation result: valid with the recorded sign-in domains, or the '
        'error code, field and offending value. Items marked "beyond the '
        'spec scenarios" follow the exact-host rule of the requirement and '
        'the network permission rules; no scenario names them.',
    'items': [
      item(
        'account-with-sign-in',
        'Scenario "Account plugin with sign-in domains"',
        manifest(
          capabilities: account,
          network: store,
          signIn: ['login.mockstore.test'],
        ),
        {
          'valid': true,
          'signInDomains': ['login.mockstore.test'],
        },
      ),
      item(
        'account-two-sign-in-hosts',
        'Several exact sign-in hosts, each matched by an exact or wildcard '
            'network entry (beyond the spec scenarios)',
        manifest(
          capabilities: account,
          network: ['*.mockstore.test', 'auth.mockstore.example'],
          signIn: ['login.mockstore.test', 'auth.mockstore.example'],
        ),
        {
          'valid': true,
          'signInDomains': ['login.mockstore.test', 'auth.mockstore.example'],
        },
      ),
      item(
        'account-without-sign-in',
        'Scenario "Account plugin without sign-in domains"',
        manifest(capabilities: account, network: store),
        invalid(inconsistent, 'permissions.signIn'),
      ),
      item(
        'account-empty-sign-in',
        'account with an empty permissions.signIn list; the requirement says '
            'non-empty (beyond the spec scenarios)',
        manifest(capabilities: account, network: store, signIn: <String>[]),
        invalid(inconsistent, 'permissions.signIn'),
      ),
      item(
        'sign-in-outside-network',
        'Scenario "Sign-in domain outside the network permissions"',
        manifest(
          capabilities: account,
          network: ['librivox.org'],
          signIn: ['accounts.example.com'],
        ),
        invalid(badPermission, 'permissions.signIn[0]', 'accounts.example.com'),
      ),
      item(
        'sign-in-without-account',
        'Scenario "Sign-in domains without account"',
        manifest(
          capabilities: ['search'],
          network: ['login.example.com'],
          signIn: ['login.example.com'],
        ),
        invalid(inconsistent, 'permissions.signIn'),
      ),
      item(
        'sign-in-wildcard',
        'A wildcard sign-in entry; sign-in hosts must be exact '
            '(beyond the spec scenarios)',
        manifest(
          capabilities: account,
          network: store,
          signIn: ['*.mockstore.test'],
        ),
        invalid(badPermission, 'permissions.signIn[0]', '*.mockstore.test'),
      ),
      item(
        'sign-in-public-suffix',
        'A bare public-suffix sign-in entry (beyond the spec scenarios)',
        manifest(capabilities: account, network: store, signIn: ['*.com']),
        invalid(badPermission, 'permissions.signIn[0]', '*.com'),
      ),
      item(
        'sign-in-with-scheme',
        'A sign-in entry with a scheme and path instead of a host name '
            '(beyond the spec scenarios)',
        manifest(
          capabilities: account,
          network: store,
          signIn: ['https://login.mockstore.test/signin'],
        ),
        invalid(
          badPermission,
          'permissions.signIn[0]',
          'https://login.mockstore.test/signin',
        ),
      ),
      item(
        'sign-in-ip-literal',
        'An IP literal sign-in entry (beyond the spec scenarios)',
        manifest(
          capabilities: account,
          network: ['192.168.1.10'],
          signIn: ['192.168.1.10'],
        ),
        invalid(badPermission, 'permissions.signIn[0]', '192.168.1.10'),
      ),
    ],
  };
}

/// Canned answers to the request for `signature` beside an unpacked package,
/// for "Signature fetch errors fail the install" (task PLG-117). Each item is
/// `{name, description, response, expected}`. A response is `{status,
/// headers?, bodyBase64?, bodyLength?}` or `{failure: timeout | offline |
/// absent-release-asset}`; `bodyLength` without `bodyBase64` stands for that
/// many bytes, so the oversize cases cost nothing to store. `expected` is
/// `unsigned`, `fetched` (the body goes on to verification) or the install
/// error code. Pure data: nothing here fetches. TEST ONLY.
Map<String, Object?> _signatureResponses() {
  final unavailable = PackageErrorCode.packageSignatureUnavailable.code;
  final signatureBody = base64Encode(signatureBytes);
  // The host's limit for the detached signature (policy.dart); the spec
  // only bounds the four files together by the 5 MB package budget.
  const limit = maxSignatureBytes;
  Map<String, Object?> item(
    String name,
    String description,
    Map<String, Object?> response,
    String expected,
  ) => {
    'name': name,
    'description': description,
    'response': response,
    'expected': expected,
  };
  return {
    'note':
        'TEST ONLY canned responses to the request for "signature". '
        'expected is unsigned (only 404, 410 or an absent release asset), '
        'fetched (the body goes on to signature verification), or the error '
        'code that fails the install. bodyLength without bodyBase64 stands '
        'for that many bytes. maxSignatureBytes is the limit the fetcher '
        'must enforce.',
    'maxSignatureBytes': limit,
    'items': [
      item('ok', 'A signature served normally', {
        'status': 200,
        'headers': {'content-type': 'application/json'},
        'bodyBase64': signatureBody,
      }, 'fetched'),
      item('not-found-404', 'Scenario "Unpacked package without a signature"', {
        'status': 404,
      }, 'unsigned'),
      item('gone-410', 'HTTP 410 also means unsigned', {
        'status': 410,
      }, 'unsigned'),
      item('absent-release-asset', 'A release without a signature asset', {
        'failure': 'absent-release-asset',
      }, 'unsigned'),
      item('timeout', 'Scenario "Signature request times out"', {
        'failure': 'timeout',
      }, unavailable),
      item('offline', 'No connection when the signature is requested', {
        'failure': 'offline',
      }, unavailable),
      item('server-error-503', 'Scenario "Signature server error"', {
        'status': 503,
      }, unavailable),
      item('server-error-500', 'Any 5xx fails the install', {
        'status': 500,
      }, unavailable),
      item('forbidden-403', 'Anything but 404 or 410 fails the install', {
        'status': 403,
      }, unavailable),
      item(
        'redirect-off-allowed-host',
        'A redirect to a host the fetcher refuses (private address)',
        {
          'status': 302,
          'headers': {'location': 'https://192.168.1.10/signature'},
        },
        unavailable,
      ),
      item('redirect-to-http', 'A redirect to a non-HTTPS address', {
        'status': 302,
        'headers': {'location': 'http://plugins.example.test/signature'},
      }, unavailable),
      item('oversize-declared', 'content-length above the signature limit', {
        'status': 200,
        'headers': {'content-length': '${limit + 1}'},
        'bodyLength': limit + 1,
      }, unavailable),
      item(
        'oversize-streamed',
        'A body that runs past the limit with no content-length',
        {'status': 200, 'bodyLength': limit + 1},
        unavailable,
      ),
      item(
        'wrong-content-type',
        'Content type is ignored; the body goes on to verification',
        {
          'status': 200,
          'headers': {'content-type': 'text/html'},
          'bodyBase64': signatureBody,
        },
        'fetched',
      ),
      item(
        'empty-body',
        'An empty 200 body goes on to verification (it is not a not-found '
            'answer, so never unsigned)',
        {'status': 200, 'bodyLength': 0},
        'fetched',
      ),
      item(
        'truncated-body',
        'Half of a signature file goes on to verification (never unsigned)',
        {
          'status': 200,
          'bodyBase64': base64Encode(
            signatureBytes.sublist(0, signatureBytes.length ~/ 2),
          ),
        },
        'fetched',
      ),
    ],
  };
}

// ---------------------------------------------------------------------------
// Unpacked packages (task PLG-115).

/// Generates the unpacked fixture set: `unpacked.json` and `<name>/<file>`
/// for each package, sorted by path.
Future<Map<String, Uint8List>> generateUnpackedFixtures() async {
  final unpacked = await _unpackedPackages(await _Keys.create());
  final out = <String, Uint8List>{
    for (final u in unpacked)
      for (final MapEntry(key: file, value: bytes) in u.files.entries)
        '${u.name}/$file': Uint8List.fromList(bytes),
    'unpacked.json': Uint8List.fromList(_json(_unpackedIndex(unpacked))),
  };
  return Map.fromEntries(
    out.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
  );
}

class _Unpacked {
  _Unpacked(this.name, this.description, this.expected, this.files);
  final String name;
  final String description;

  /// A trust (as in `good.json`) or an error code.
  final String expected;

  /// File name -> bytes, in the order a host serves them.
  final Map<String, List<int>> files;

  bool get good => !expected.contains('.');
}

Map<String, Object?> _unpackedIndex(List<_Unpacked> items) => {
  'note':
      'Unpacked packages: each directory holds the files a web host serves '
      'beside manifest.json (a missing signature answers not found). Staged '
      'with UnpackedSource and validated with UnpackedPackageValidator '
      'against keys/keyring.json and the host API, each must give exactly '
      'expectedTrust (one of first-party, publisher-signed-pinned, '
      'publisher-signed-unknown, unsigned) or expectedCode.',
  'items': [
    for (final u in items)
      {
        'name': u.name,
        'description': u.description,
        'files': u.files.keys.toList(),
        if (u.good) 'expectedTrust': u.expected else 'expectedCode': u.expected,
      },
  ],
};

Map<String, List<int>> _filesOf(List<ZipEntry> entries) => {
  for (final e in entries) e.name: e.data,
};

/// A bundle that is not JavaScript at all (no forbidden magic at the start).
Uint8List _garbageBundle() =>
    Uint8List.fromList([for (var i = 0; i < 1024; i++) (i * 167 + 13) & 0xFF]);

/// A bundle with a syntax error: any parser would refuse it.
final List<int> _syntaxErrorBundle = utf8.encode(
  'globalThis.plugin = { search( { return [; } \u0000 }}}\n',
);

Future<List<_Unpacked>> _unpackedPackages(_Keys k) async {
  final fp = k.firstParty;
  final out = <_Unpacked>[];
  void add(
    String name,
    String description,
    String expected,
    List<ZipEntry> entries,
  ) => out.add(_Unpacked(name, description, expected, _filesOf(entries)));

  final hashMissing = PackageErrorCode.packageHashMissing.code;
  final mismatch = PackageErrorCode.packageHashMismatch.code;
  final invalidField = PackageErrorCode.manifestInvalidField.code;
  final badSignature = PackageErrorCode.packageBadSignature.code;
  final original = utf8.encode(bundleSource);

  // -- Accepted ---------------------------------------------------------
  add(
    'first-party-signed',
    'Signed by the first-party key; bundle, icon and signature beside it',
    'first-party',
    await _entries(signer: fp),
  );
  add(
    'pinned-publisher-signed',
    'Signed by a publisher key the keyring lists as unverified',
    'publisher-signed-pinned',
    await _entries(signer: k.pinned),
  );
  add(
    'unknown-publisher-signed',
    'Signed by a key the host does not know',
    'publisher-signed-unknown',
    await _entries(signer: k.unknown),
  );
  add(
    'unsigned',
    'No signature (its request answers not found) and no icon',
    'unsigned',
    await _entries(iconName: null),
  );
  final (canonicalEntries, canonicalManifest) = await _build(signer: fp);
  add(
    'signed-non-canonical-manifest',
    'manifest.json served with reversed key order and indentation; the '
        'signature covers the canonical form, so it still verifies',
    'first-party',
    _replaceData(
      canonicalEntries,
      'manifest.json',
      utf8.encode(
        const JsonEncoder.withIndent('   ')
            .convert(_reversedKeys(canonicalManifest)),
      ),
    ),
  );
  add(
    'syntax-error-bundle-matching-hash',
    'A bundle no JavaScript parser accepts, with its correct hash: '
        'validation never parses it, so it passes',
    'unsigned',
    await _entries(bundle: _syntaxErrorBundle, iconName: null),
  );
  add(
    'binary-bundle-matching-hash',
    'A bundle of binary garbage with its correct hash: only hashed, so it '
        'passes validation',
    'unsigned',
    await _entries(bundle: _garbageBundle(), iconName: null),
  );

  // -- Hash declaration -------------------------------------------------
  add(
    'hash-missing',
    'Scenario "Missing hash is rejected": bundle.sha256 absent',
    hashMissing,
    await _entries(
      overrides: {
        'bundle': {'file': 'plugin.js'},
      },
    ),
  );
  add(
    'hash-missing-signed',
    'A valid first-party signature over a manifest without bundle.sha256',
    hashMissing,
    await _entries(
      signer: fp,
      overrides: {
        'bundle': {'file': 'plugin.js'},
      },
    ),
  );
  add(
    'hash-null',
    'bundle.sha256 is JSON null',
    hashMissing,
    await _entries(
      overrides: {
        'bundle': {'file': 'plugin.js', 'sha256': null},
      },
    ),
  );
  final goodHash = _sha(original);
  for (final MapEntry(key: name, value: hash) in {
    'hash-uppercase': goodHash.toUpperCase(),
    'hash-not-hex': 'z' * 64,
    'hash-too-short': goodHash.substring(2),
    'hash-with-prefix': 'sha256:$goodHash',
  }.entries) {
    add(
      name,
      'bundle.sha256 is not 64 lowercase hex digits (signed)',
      invalidField,
      await _entries(
        signer: fp,
        overrides: {
          'bundle': {'file': 'plugin.js', 'sha256': hash},
        },
      ),
    );
  }

  // -- Hash binding -----------------------------------------------------
  add(
    'hash-of-other-file',
    'bundle.sha256 is the hash of the icon, signed',
    mismatch,
    await _entries(
      signer: fp,
      overrides: {
        'bundle': {'file': 'plugin.js', 'sha256': _sha(pngIcon)},
      },
    ),
  );
  final signed = await _entries(signer: fp);
  add(
    'bundle-one-byte-modified',
    'Scenario "Hash mismatch": one byte of the signed bundle changed',
    mismatch,
    _replaceData(signed, 'plugin.js', [...original]..[0] ^= 0x01),
  );
  add(
    'bundle-truncated',
    'The signed bundle cut short by one byte',
    mismatch,
    _replaceData(signed, 'plugin.js', original.sublist(0, original.length - 1)),
  );
  add(
    'bundle-extended',
    'One byte appended to the signed bundle',
    mismatch,
    _replaceData(signed, 'plugin.js', [...original, 0x0A]),
  );
  add(
    'bundle-swapped',
    'The signature is valid but the host serves another script as bundle',
    mismatch,
    _replaceData(
      signed,
      'plugin.js',
      utf8.encode('globalThis.plugin = { search() { return [1]; } };\n'),
    ),
  );
  add(
    'syntax-error-bundle-wrong-hash',
    'A bundle no parser accepts under a signed manifest hashing another',
    mismatch,
    _replaceData(signed, 'plugin.js', _syntaxErrorBundle),
  );
  add(
    'binary-bundle-wrong-hash',
    'Binary garbage served as the bundle of a signed manifest',
    mismatch,
    _replaceData(signed, 'plugin.js', _garbageBundle()),
  );
  final other = await _entries(
    signer: fp,
    bundle: utf8.encode('globalThis.plugin = { search() { return []; } };'),
  );
  add(
    'manifest-swapped',
    'Another validly signed manifest and signature (of another bundle) '
        'served with the original bundle',
    mismatch,
    _replaceData(
      _replaceData(signed, 'manifest.json', _dataOf(other, 'manifest.json')),
      'signature',
      _dataOf(other, 'signature'),
    ),
  );
  add(
    'icon-modified',
    'One byte of the signed icon changed',
    mismatch,
    _replaceData(signed, 'icon.png', [...pngIcon]..[20] ^= 0x01),
  );

  // -- Signature --------------------------------------------------------
  final described = await _entries(
    signer: fp,
    overrides: {'description': 'Another manifest by the same key.'},
  );
  add(
    'signature-of-other-manifest',
    'The bundle matches its hash but the signature is for another manifest',
    badSignature,
    _replaceData(signed, 'signature', _dataOf(described, 'signature')),
  );
  final edited = _manifestOf(signed)..['description'] = 'Edited.';
  add(
    'manifest-edited-after-signing',
    'A value of the signed manifest changed',
    badSignature,
    _replaceData(signed, 'manifest.json', _jsonBytes(edited)),
  );
  add(
    'signature-stripped',
    'The manifest names a key but the signature '
        'answers not found',
    badSignature,
    [
      for (final e in signed)
        if (e.name != 'signature') e,
    ],
  );

  // -- API version ------------------------------------------------------
  for (final (name, version, code) in [
    ('api-newer-minor', '1.3', PackageErrorCode.packageApiTooNew),
    ('api-newer-major', '2.0', PackageErrorCode.packageApiTooNew),
    ('api-retired-major', '0.9', PackageErrorCode.packageApiUnsupported),
  ]) {
    add(
      name,
      'Signed manifest declaring apiVersion $version (host API '
      '${hostSupportedApi.major}.${hostSupportedApi.minor})',
      code.code,
      await _entries(signer: fp, overrides: {'apiVersion': version}),
    );
  }
  return out;
}

/// Object members in reverse order at every level.
Object? _reversedKeys(Object? v) => switch (v) {
  final Map<String, Object?> m => {
    for (final key in m.keys.toList().reversed) key: _reversedKeys(m[key]),
  },
  final List<Object?> l => [for (final x in l) _reversedKeys(x)],
  _ => v,
};
