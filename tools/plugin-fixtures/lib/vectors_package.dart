/// Source of truth of `vectors/package.json` (task PLG-120): package level
/// cases. Archives are described declaratively (entries) or by reference to a
/// fixture file of the hostile corpus. See `vectors/README.md`.
library;

import 'dart:convert';
import 'dart:io';

import 'vectors_support.dart';

/// Where fixture references resolve, relative to the repository root.
const fixtureBase = 'packages/golpo_plugin_host/test/fixtures/packages';

/// Limits the vectors assume (the host's policy constants; a test asserts the
/// equality).
const packageLimits = <String, int>{
  'maxPackageBytes': 5 * 1024 * 1024,
  'maxManifestBytes': 256 * 1024,
  'maxIconBytes': 256 * 1024,
  'maxSignatureBytes': 16 * 1024,
  'maxArchiveBytes': 5 * 1024 * 1024 + 64 * 1024,
  'maxArchiveEntries': 16,
  'maxEntryNameBytes': 255,
  'maxPackageFileNameLength': 100,
};

/// Error codes no package vector can express, with the reason (a test
/// asserts every other code is covered by a manifest or package vector).
const packageCoverageExceptions = <String, String>{
  'package.api-too-new':
      'The archive reader and verifier do not compare apiVersion with the '
      'host (checkApiCompatibility runs when the plugin is installed or '
      'launched); the rule is covered by the apiCompatibility cases of '
      'manifest.json.',
  'package.api-unsupported':
      'As package.api-too-new: covered by the apiCompatibility cases of '
      'manifest.json.',
  'package.bundle-other-host':
      'Raised only by the unpacked-form adapter (add-plugin-runtime 1.14), '
      'which has no archive to describe.',
  'package.unpacked-disabled':
      'Raised only when an unpacked install is refused in App Store-safe '
      'mode (task 1.14); no archive is involved.',
  'package.signature-unavailable':
      'Raised only when the signature request of an unpacked package fails '
      'for a reason other than not found (task 1.19); see '
      'signature-responses/responses.json of the fixture set.',
};

const _unsafe = 'package.unsafe-path';
const _unexpected = 'package.unexpected-entry';
const _tooLarge = 'package.too-large';
const _unreadable = 'package.unreadable';
const _badSignature = 'package.bad-signature';
const _hashMismatch = 'package.hash-mismatch';
const _hashMissing = 'package.hash-missing';
const _bundlePath = 'package.bundle-path-invalid';
const _bundleMissing = 'package.bundle-missing';
const _invalidField = 'manifest.invalid-field';

const _bundleText = 'globalThis.plugin = { search() { return []; } };\n';

/// PNG signature, as base64 (8 bytes).
const _pngMagic = 'iVBORw0KGgo=';

Map<String, Object?> _entry(
  String name,
  Content content, {
  String method = 'deflate',
  String kind = 'file',
}) => {
  'name': name,
  'content': content.toJson(),
  if (method != 'deflate') 'method': method,
  if (kind != 'file') 'kind': kind,
};

/// A manifest for the package cases. `$sha256(<entry name>)` in a string is
/// replaced by the SHA-256 of that entry's content.
Map<String, Object?> _manifest({
  String bundleFile = 'plugin.js',
  Object? bundleSha,
  String? iconFile,
  Object? iconSha,
  Map<String, Object?> set = const {},
  List<String> remove = const [],
}) {
  final m = <String, Object?>{
    'id': 'org.example.catalog',
    'name': 'Example Catalog',
    'version': '1.2.0',
    'author': {'name': 'Example Author'},
    'description': 'Searches the example catalogue.',
    'apiVersion': '1.0',
    'capabilities': ['search'],
    'permissions': {
      'network': ['catalog.example.org'],
      'secureStorage': false,
    },
    'bundle': {
      'file': bundleFile,
      'sha256': bundleSha ?? '\$sha256($bundleFile)',
    },
    if (iconFile != null)
      'icon': {'file': iconFile, 'sha256': iconSha ?? '\$sha256($iconFile)'},
  };
  m.addAll(set);
  remove.forEach(m.remove);
  return m;
}

Map<String, Object?> _bundleEntry([
  String name = 'plugin.js',
  String method = 'deflate',
]) => _entry(name, const Content.text(_bundleText), method: method);

Map<String, Object?> _manifestEntry(
  Map<String, Object?> manifest, {
  String method = 'deflate',
  int? padTo,
}) => _entry(
  'manifest.json',
  Content.json(manifest, padTo: padTo),
  method: method,
);

Map<String, Object?> _icon([String name = 'icon.png']) => _entry(
  name,
  name.endsWith('.svg')
      ? const Content.text('<svg xmlns="http://www.w3.org/2000/svg"/>')
      : const Content.base64(_pngMagic, padTo: 72, padByte: 7),
);

/// Manifest plus bundle, the smallest package.
List<Map<String, Object?>> _minimal({
  Map<String, Object?>? manifest,
  String method = 'deflate',
}) => [
  _manifestEntry(manifest ?? _manifest(), method: method),
  _bundleEntry('plugin.js', method),
];

class _Builder {
  final cases = <Map<String, Object?>>[];

  void ok(
    String name,
    String description,
    List<Map<String, Object?>> entries, {
    String trust = 'unsigned',
  }) => cases.add({
    'name': name,
    'description': description,
    'archive': {'entries': entries},
    'expected': {'ok': true, 'trust': trust},
  });

  void bad(
    String name,
    String description,
    List<Map<String, Object?>> entries,
    String code,
  ) => cases.add({
    'name': name,
    'description': description,
    'archive': {'entries': entries},
    'expected': {'ok': false, 'code': code},
  });
}

/// The whole `package.json` vector file. [fixtureRoot] is the directory of
/// the committed fixture set (`corpus.json`, `good.json`).
Map<String, Object?> packageVectors(Directory fixtureRoot) {
  final b = _Builder();
  _accepted(b);
  _entryNames(b);
  _layout(b);
  _sizes(b);
  _manifestInPackage(b);
  _hashes(b);
  _signatures(b);
  final cases = [...b.cases, ..._fromFixtures(fixtureRoot)];
  return {
    'format': vectorFormat,
    'note':
        'Generated by tools/plugin-fixtures (make plugin-fixtures); do not '
        'edit by hand. Schema: vectors/README.md.',
    'fixtureBase': fixtureBase,
    'keyring': 'keys/keyring.json',
    'limits': packageLimits,
    'coverageExceptions': packageCoverageExceptions,
    'cases': cases,
  };
}

void _accepted(_Builder b) {
  b.ok(
    'minimal-deflated',
    'manifest.json and the bundle, deflated, unsigned.',
    _minimal(),
  );
  b.ok(
    'minimal-stored',
    'The same package with every entry stored (method 0).',
    _minimal(method: 'stored'),
  );
  b.ok('bundle-listed-before-manifest', 'Entry order does not matter.', [
    _bundleEntry(),
    _manifestEntry(_manifest()),
  ]);
  b.ok('png-icon', 'A PNG icon named by the manifest.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.png')),
    _icon(),
  ]);
  b.ok('svg-icon', 'An SVG icon named by the manifest.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.svg')),
    _icon('icon.svg'),
  ]);
  b.ok(
    'custom-bundle-name',
    'The bundle may have any flat name ending in .js.',
    [
      _manifestEntry(_manifest(bundleFile: 'catalog-1.2.0.js')),
      _bundleEntry('catalog-1.2.0.js'),
    ],
  );
  b.ok(
    'bundle-name-100-characters',
    'A bundle file name of exactly 100 characters.',
    [
      _manifestEntry(_manifest(bundleFile: '${'b' * 97}.js')),
      _bundleEntry('${'b' * 97}.js'),
    ],
  );
  b.bad(
    'bundle-name-101-characters',
    'A bundle file name of 101 characters is not a file name the layout '
        'allows (the reader refuses the entry before it reads the '
        'manifest).',
    [
      _manifestEntry(_manifest(bundleFile: '${'b' * 98}.js')),
      _bundleEntry('${'b' * 98}.js'),
    ],
    _unexpected,
  );
  b.ok(
    'manifest-keys-in-any-order',
    'Member order in manifest.json is irrelevant.',
    [
      _entry(
        'manifest.json',
        Content.json(Map.fromEntries(_manifest().entries.toList().reversed)),
      ),
      _bundleEntry(),
    ],
  );
}

void _entryNames(_Builder b) {
  void extra(String name, String why, String entryName, String code) => b.bad(
    name,
    why,
    [..._minimal(), _entry(entryName, const Content.text('x'))],
    code,
  );

  extra('name-dotdot', 'An extra entry ../evil.js.', '../evil.js', _unsafe);
  extra(
    'name-dotdot-deep',
    'Traversal after a segment.',
    'a/../../evil.js',
    _unsafe,
  );
  extra(
    'name-dotdot-manifest',
    'The spec example ../../manifest.json.',
    '../../manifest.json',
    _unsafe,
  );
  extra('name-absolute', 'An absolute path.', '/etc/evil.js', _unsafe);
  extra(
    'name-absolute-root',
    'An absolute path to a flat name.',
    '/plugin.js',
    _unsafe,
  );
  extra('name-backslash', 'Windows separators.', r'dir\evil.js', _unsafe);
  extra(
    'name-backslash-traversal',
    'Windows traversal.',
    r'..\evil.js',
    _unsafe,
  );
  extra('name-drive-letter', 'A drive letter.', r'C:\evil.js', _unsafe);
  extra(
    'name-drive-letter-relative',
    'A drive-relative path.',
    'C:evil.js',
    _unsafe,
  );
  extra(
    'name-alternate-stream',
    'An NTFS alternate data stream.',
    'plugin.js:stream',
    _unsafe,
  );
  extra('name-dot-segment', 'A leading ./ segment.', './evil.js', _unsafe);
  extra('name-single-dot', 'The name ".".', '.', _unsafe);
  extra('name-double-dot', 'The name "..".', '..', _unsafe);
  extra('name-empty-segment', 'Two slashes in a row.', 'a//b.js', _unsafe);
  extra('name-empty', 'An empty name.', '', _unsafe);
  extra('name-nul', 'A NUL character.', 'evil.js\u0000.txt', _unsafe);
  extra('name-control-character', 'A line feed.', 'evil\n.js', _unsafe);
  extra(
    'name-bidi-override',
    'U+202E, which reverses display order.',
    'evil\u202Ejs.txt',
    _unsafe,
  );
  extra('name-zero-width-space', 'U+200B.', 'ev\u200Bil.js', _unsafe);
  extra(
    'name-over-255-bytes',
    'A name of 256 bytes.',
    '${'a' * 253}.js',
    _unsafe,
  );
  extra(
    'name-255-bytes',
    'A name of exactly 255 bytes: allowed length, but not an allowed file.',
    '${'a' * 252}.js',
    _unexpected,
  );
  extra('name-non-ascii', 'A non-ASCII name.', 'plügin.js', _unsafe);
  extra('name-hidden-file', 'A hidden file.', '.DS_Store', _unexpected);
  extra(
    'name-extra-flat-file',
    'A flat file the manifest does not name.',
    'extra.js',
    _unexpected,
  );
  extra(
    'name-second-bundle-like-file',
    'A second script.',
    'plugin2.js',
    _unexpected,
  );
  extra(
    'name-signature-lookalike',
    'signature.sig is not the signature.',
    'signature.sig',
    _unexpected,
  );
  extra(
    'name-reserved-windows-device',
    'A Windows device name.',
    'NUL.js',
    _unexpected,
  );
  extra('name-trailing-dot', 'A trailing dot.', 'evil.js.', _unexpected);
  extra(
    'name-subdirectory-file',
    'A file in a subdirectory.',
    'lib/native.so',
    _unexpected,
  );
  extra(
    'name-macos-resource-fork',
    'A macOS resource fork.',
    '__MACOSX/._plugin.js',
    _unexpected,
  );
  extra('name-directory', 'A directory entry.', 'lib/', _unexpected);
  extra(
    'name-nested-archive-name',
    'A nested archive by name.',
    'inner.golpo',
    _unexpected,
  );

  b.bad('duplicate-bundle-name', 'Two entries named plugin.js.', [
    ..._minimal(),
    _bundleEntry(),
  ], _unsafe);
  b.bad('duplicate-manifest-name', 'Two entries named manifest.json.', [
    ..._minimal(),
    _manifestEntry(_manifest()),
  ], _unsafe);
  b.bad('duplicate-signature-name', 'Two entries named signature.', [
    ..._minimal(),
    _entry('signature', const Content.text('{}')),
    _entry('signature', const Content.text('{}')),
  ], _unsafe);
  b.bad('case-collision-bundle', 'plugin.js and Plugin.js in one archive.', [
    ..._minimal(),
    _entry('Plugin.js', const Content.text('x')),
  ], _unsafe);
  b.bad(
    'case-collision-manifest',
    'manifest.json and MANIFEST.JSON in one archive.',
    [..._minimal(), _entry('MANIFEST.JSON', const Content.text('{}'))],
    _unsafe,
  );
  b.bad('case-collision-signature', 'signature and Signature in one archive.', [
    ..._minimal(),
    _entry('signature', const Content.text('{}')),
    _entry('Signature', const Content.text('{}')),
  ], _unsafe);
  b.bad(
    'manifest-name-wrong-case',
    'Only Manifest.json: names are case sensitive, so manifest.json is '
        'absent.',
    [_entry('Manifest.json', Content.json(_manifest())), _bundleEntry()],
    _unreadable,
  );
  b.bad('symlink-bundle', 'plugin.js is a symbolic link.', [
    _manifestEntry(_manifest()),
    _entry('plugin.js', const Content.text('/etc/passwd'), kind: 'symlink'),
  ], _unsafe);
  b.bad('symlink-extra-entry', 'An extra entry that is a symbolic link.', [
    ..._minimal(),
    _entry('link', const Content.text('/'), kind: 'symlink'),
  ], _unsafe);
  b.bad('fifo-extra-entry', 'An extra entry that is a FIFO.', [
    ..._minimal(),
    _entry('pipe', const Content.text(''), kind: 'fifo'),
  ], _unsafe);
  b.bad(
    'directory-attributes-flat-name',
    'A flat name carrying directory attributes.',
    [
      ..._minimal(),
      _entry('assets', const Content.text(''), kind: 'directory'),
    ],
    _unexpected,
  );
}

void _layout(_Builder b) {
  b.bad('no-entries', 'An archive with no entries.', const [], _unreadable);
  b.bad('no-manifest', 'No manifest.json.', [_bundleEntry()], _unreadable);
  b.bad('no-bundle', 'The bundle named by the manifest is absent.', [
    _manifestEntry(_manifest(bundleSha: dummySha256)),
  ], _bundleMissing);
  b.bad(
    'wrong-bundle-present',
    'A different .js file than the one the manifest names.',
    [
      _manifestEntry(_manifest(bundleSha: dummySha256)),
      _bundleEntry('other.js'),
    ],
    _unexpected,
  );
  b.bad('icon-not-declared', 'An icon entry the manifest does not declare.', [
    ..._minimal(),
    _icon(),
  ], _unexpected);
  b.bad(
    'icon-declared-but-absent',
    'The manifest declares an icon that is not in the archive.',
    _minimal(
      manifest: _manifest(iconFile: 'icon.png', iconSha: dummySha256),
    ),
    _invalidField,
  );
  b.bad('icon-not-an-image', 'icon.png holds text, not PNG data.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.png')),
    _entry('icon.png', const Content.text('not an image')),
  ], _unexpected);
  b.bad('icon-wrong-extension', 'An icon named icon.gif.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.gif')),
    _entry('icon.gif', const Content.base64('R0lGODlhAQABAAAAACw=')),
  ], _invalidField);
  b.bad('two-icons', 'icon.png and icon.svg, only one declared.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.png')),
    _icon(),
    _icon('icon.svg'),
  ], _unexpected);
  for (final (name, file) in const [
    ('subdirectory', 'dir/plugin.js'),
    ('parent-traversal', '../plugin.js'),
    ('absolute', '/plugin.js'),
    ('absolute-url', 'https://evil.example/plugin.js'),
    ('not-javascript', 'plugin.txt'),
    ('empty', ''),
    ('backslash', r'dir\plugin.js'),
    ('only-extension', '.js'),
  ]) {
    b.bad('bundle-file-$name', 'manifest bundle.file is ${jsonEncode(file)}.', [
      _manifestEntry(_manifest(bundleFile: file, bundleSha: dummySha256)),
      _bundleEntry(),
    ], _bundlePath);
  }
  b.bad(
    'signature-only',
    'A signature entry without manifest.json and bundle.',
    [_entry('signature', const Content.text('{}'))],
    _unreadable,
  );
}

void _sizes(_Builder b) {
  // 1024 bytes of manifest plus the bundle make exactly the budget.
  const budget = 5 * 1024 * 1024;
  b.ok(
    'total-exactly-5-mb',
    'Manifest padded to 1024 bytes plus a bundle that brings the total to '
        'exactly 5 MB (5242880 bytes).',
    [
      _manifestEntry(_manifest(), padTo: 1024),
      _entry('plugin.js', const Content.text('//', padTo: budget - 1024)),
    ],
  );
  b.bad('total-5-mb-plus-one', 'The same package one byte over 5 MB.', [
    _manifestEntry(_manifest(), padTo: 1024),
    _entry('plugin.js', const Content.text('//', padTo: budget - 1024 + 1)),
  ], _tooLarge);
  b.bad(
    'bundle-far-over-5-mb',
    'A 6 MB bundle of spaces (a few KB deflated).',
    [
      _manifestEntry(_manifest()),
      _entry('plugin.js', const Content.text('//', padTo: 6 * 1024 * 1024)),
    ],
    _tooLarge,
  );
  b.ok(
    'manifest-exactly-256-kb',
    'A manifest of exactly 262144 bytes (padded with spaces).',
    [_manifestEntry(_manifest(), padTo: 256 * 1024), _bundleEntry()],
  );
  b.bad('manifest-256-kb-plus-one', 'A manifest of 262145 bytes.', [
    _manifestEntry(_manifest(), padTo: 256 * 1024 + 1),
    _bundleEntry(),
  ], _tooLarge);
  b.ok('icon-exactly-256-kb', 'A PNG icon of exactly 262144 bytes.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.png')),
    _entry(
      'icon.png',
      const Content.base64(_pngMagic, padTo: 256 * 1024, padByte: 7),
    ),
  ]);
  b.bad('icon-256-kb-plus-one', 'A PNG icon of 262145 bytes.', [
    ..._minimal(manifest: _manifest(iconFile: 'icon.png')),
    _entry(
      'icon.png',
      const Content.base64(_pngMagic, padTo: 256 * 1024 + 1, padByte: 7),
    ),
  ], _tooLarge);
  b.bad(
    'signature-16-kb',
    'A 16384 byte signature file is within the limit but is not a '
        'signature.',
    [
      ..._minimal(),
      _entry('signature', const Content.text('{', padTo: 16 * 1024)),
    ],
    _badSignature,
  );
  b.bad('signature-16-kb-plus-one', 'A 16385 byte signature file.', [
    ..._minimal(),
    _entry('signature', const Content.text('{', padTo: 16 * 1024 + 1)),
  ], _tooLarge);
  b.bad('sixteen-extra-entries', 'The two required entries plus 16 more.', [
    ..._minimal(),
    for (var i = 0; i < 16; i++) _entry('f$i', const Content.text('x')),
  ], _unexpected);
}

void _manifestInPackage(_Builder b) {
  // Manifest defects reach the install pipeline as the same codes the
  // manifest vectors pin; one end-to-end sample for each manifest.* code.
  void manifestText(String name, String why, Content content, String code) => b
      .bad(name, why, [_entry('manifest.json', content), _bundleEntry()], code);
  void manifest(String name, String why, Map<String, Object?> m, String code) =>
      manifestText(name, why, Content.json(m), code);

  manifestText(
    'manifest-empty',
    'A zero byte manifest.json.',
    const Content.text(''),
    'manifest.malformed',
  );
  manifestText(
    'manifest-not-json',
    'A manifest that is not JSON.',
    const Content.text('this is not json'),
    'manifest.malformed',
  );
  manifestText(
    'manifest-top-level-array',
    'A manifest whose top level is an array.',
    const Content.text('[]'),
    'manifest.malformed',
  );
  manifestText(
    'manifest-depth-33',
    'A manifest nested 33 deep.',
    Content.text('{"x":${'[' * 32}1${']' * 32},"id":"org.example.catalog"}'),
    'manifest.malformed',
  );
  manifestText(
    'manifest-byte-order-mark',
    'A manifest starting with a UTF-8 byte order mark.',
    Content.bytes([0xEF, 0xBB, 0xBF, ...utf8.encode(jsonEncode(_manifest()))]),
    'manifest.invalid-encoding',
  );
  manifestText(
    'manifest-invalid-utf8',
    'A manifest with a lone 0xFF byte inside a string.',
    Content.bytes([...utf8.encode('{"id":"'), 0xFF, ...utf8.encode('"}')]),
    'manifest.invalid-encoding',
  );
  manifestText(
    'manifest-duplicate-key',
    'A manifest repeating its id.',
    Content.text(
      jsonEncode(_manifest()).replaceFirst('{', '{"id":"org.other.thing",'),
    ),
    'manifest.duplicate-key',
  );
  manifest(
    'manifest-missing-field',
    'A manifest without version.',
    _manifest(bundleSha: dummySha256, remove: const ['version']),
    'manifest.missing-field',
  );
  manifest(
    'manifest-invalid-field',
    'A manifest with a malformed id.',
    _manifest(bundleSha: dummySha256, set: const {'id': 'LibriVox Catalog'}),
    _invalidField,
  );
  manifest(
    'manifest-unknown-capability',
    'A manifest with an unknown capability.',
    _manifest(
      bundleSha: dummySha256,
      set: const {
        'capabilities': ['filesystem'],
      },
    ),
    'manifest.unknown-capability',
  );
  manifest(
    'manifest-invalid-permission',
    'A manifest with a wildcard on a public suffix.',
    _manifest(
      bundleSha: dummySha256,
      set: const {
        'permissions': {
          'network': ['*.com'],
          'secureStorage': false,
        },
      },
    ),
    'manifest.invalid-permission',
  );
  manifest(
    'manifest-inconsistent-permissions',
    'account without secure storage.',
    _manifest(
      bundleSha: dummySha256,
      set: const {
        'capabilities': ['account'],
        'permissions': {
          'network': ['*.mockstore.test'],
          'signIn': ['login.mockstore.test'],
          'secureStorage': false,
        },
      },
    ),
    'manifest.inconsistent-permissions',
  );
  manifest(
    'manifest-invalid-setting',
    'A password setting.',
    _manifest(
      bundleSha: dummySha256,
      set: const {
        'settings': [
          {'key': 'pw', 'label': 'Password', 'type': 'password', 'default': ''},
        ],
      },
    ),
    'manifest.invalid-setting',
  );
  manifest(
    'manifest-key-id-malformed',
    'A keyId that is not an Ed25519 key id.',
    _manifest(bundleSha: dummySha256, set: const {'keyId': 'not-a-key-id'}),
    _invalidField,
  );
  b.ok(
    'manifest-unknown-members-accepted',
    'Unknown manifest members do not stop a package.',
    _minimal(
      manifest: _manifest(set: const {'homepage': 'https://example.org'}),
    ),
  );
}

void _hashes(_Builder b) {
  b.bad(
    'bundle-hash-mismatch',
    'The manifest declares a SHA-256 that is not the bundle hash.',
    _minimal(manifest: _manifest(bundleSha: dummySha256)),
    _hashMismatch,
  );
  b.bad(
    'bundle-hash-missing',
    'bundle.sha256 absent.',
    _minimal(
      manifest: _manifest(
        set: const {
          'bundle': {'file': 'plugin.js'},
        },
      ),
    ),
    _hashMissing,
  );
  b.bad(
    'bundle-hash-uppercase',
    'bundle.sha256 in uppercase hex.',
    _minimal(manifest: _manifest(bundleSha: dummySha256.toUpperCase())),
    _invalidField,
  );
  b.bad(
    'bundle-hash-63-characters',
    'bundle.sha256 one digit short.',
    _minimal(manifest: _manifest(bundleSha: dummySha256.substring(1))),
    _invalidField,
  );
  b.bad(
    'bundle-hash-65-characters',
    'bundle.sha256 one digit too long.',
    _minimal(manifest: _manifest(bundleSha: '0$dummySha256')),
    _invalidField,
  );
  b.bad(
    'bundle-hash-not-hex',
    'bundle.sha256 with a non-hex digit.',
    _minimal(manifest: _manifest(bundleSha: 'g${dummySha256.substring(1)}')),
    _invalidField,
  );
  b.bad(
    'icon-hash-mismatch',
    'The manifest declares an icon SHA-256 that is not the icon hash.',
    [
      ..._minimal(
        manifest: _manifest(iconFile: 'icon.png', iconSha: dummySha256),
      ),
      _icon(),
    ],
    _hashMismatch,
  );
  b.bad('icon-hash-missing', 'icon.sha256 absent.', [
    ..._minimal(
      manifest: _manifest(
        iconFile: 'icon.png',
        set: const {
          'icon': {'file': 'icon.png'},
        },
      ),
    ),
    _icon(),
  ], _hashMissing);
}

void _signatures(_Builder b) {
  b.bad(
    'signature-garbage',
    'A signature entry that is not JSON, on a manifest without keyId.',
    [..._minimal(), _entry('signature', const Content.text('not json'))],
    _badSignature,
  );
  b.bad('signature-empty', 'A zero byte signature entry.', [
    ..._minimal(),
    _entry('signature', const Content.text('')),
  ], _badSignature);
  b.bad(
    'signature-on-manifest-without-key-id',
    'A well-formed signature file for a manifest that names no key.',
    [
      ..._minimal(),
      _entry(
        'signature',
        const Content.text(
          '{"keyId":"ed25519:AAAA","alg":"ed25519","sig":"AAAA"}',
        ),
      ),
    ],
    _badSignature,
  );
  b.bad(
    'signature-stripped',
    'The manifest names a key (the first-party test key) but the archive has '
        'no signature.',
    _minimal(
      manifest: _manifest(
        set: const {
          'keyId': 'ed25519:7x9BFvdpmnyzXl-z2mS35NvLYY2j8mvVdLGpidwtB7w',
        },
      ),
    ),
    _badSignature,
  );
}

/// One case for every corpus and good package of the committed fixture set,
/// by reference.
List<Map<String, Object?>> _fromFixtures(Directory root) {
  Map<String, Object?> read(String name) =>
      jsonDecode(File('${root.path}/$name').readAsStringSync())!
          as Map<String, Object?>;
  final out = <Map<String, Object?>>[];
  for (final item
      in (read('good.json')['items']! as List<Object?>)
          .cast<Map<String, Object?>>()) {
    final file = item['file']! as String;
    out.add({
      'name': 'fixture-${_stem(file)}',
      'description': item['description'],
      'archive': {'fixture': file},
      'expected': {'ok': true, 'trust': item['expectedTrust']},
    });
  }
  for (final item
      in (read('corpus.json')['items']! as List<Object?>)
          .cast<Map<String, Object?>>()) {
    final file = item['file']! as String;
    out.add({
      'name': 'fixture-${_stem(file)}',
      'description': item['description'],
      'archive': {'fixture': file},
      'expected': {'ok': false, 'code': item['expectedCode']},
    });
  }
  return out;
}

String _stem(String file) => file.split('/').last.replaceAll('.golpo', '');
