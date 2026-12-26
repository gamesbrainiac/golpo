/// Seeded generators of hostile and almost-valid plugin packages and
/// manifests for `package_fuzz_test.dart`.
///
/// Every mutation names what the documented rules say about its result:
/// [Cert.reject] (a rule is certainly broken, so acceptance is a bug),
/// [Cert.accept] (the package is still valid, so refusal is a bug) or
/// [Cert.unknown] (the test only checks the invariants).
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/zip_builder.dart';

/// [noop]: the mutation found nothing to change (an empty list or object an
/// earlier mutation left behind). It says nothing about the result, so
/// [combine] ignores it and the case notes name it.
enum Cert { reject, accept, unknown, noop }

/// Note appended to the name of a mutation that did nothing.
const noopNote = ' (nothing to change)';

/// Cert of a sequence of mutations: a single one keeps its own; all-benign
/// stays benign; any mix is unknown (a later mutation might undo an earlier).
Cert combine(List<Cert> all) {
  final certs = [
    for (final c in all)
      if (c != Cert.noop) c,
  ];
  if (certs.isEmpty) return all.isEmpty ? Cert.accept : Cert.unknown;
  if (certs.length == 1) return certs.first;
  if (certs.every((c) => c == Cert.accept)) return Cert.accept;
  return Cert.unknown;
}

class Rng {
  Rng(int seed) : r = Random(seed);
  final Random r;

  int n(int max) => max <= 0 ? 0 : r.nextInt(max);
  int range(int lo, int hi) => lo + n(hi - lo + 1);
  bool chance(double p) => r.nextDouble() < p;
  T pick<T>(List<T> items) => items[n(items.length)];
  Uint8List bytes(int length) =>
      Uint8List.fromList([for (var i = 0; i < length; i++) r.nextInt(256)]);
  String text(int length) => String.fromCharCodes([
    for (var i = 0; i < length; i++) 0x61 + r.nextInt(26),
  ]);

  /// Index drawn by weights.
  int weighted(List<double> weights) {
    final total = weights.fold(0.0, (a, b) => a + b);
    var x = r.nextDouble() * total;
    for (var i = 0; i < weights.length; i++) {
      x -= weights[i];
      if (x < 0) return i;
    }
    return weights.length - 1;
  }
}

// ------------------------------------------------------------------ zip model

/// A mutable twin of [ZipEntry] (which is immutable).
class E {
  E(this.role, this.name, this.data);

  E.copy(E o)
    : role = o.role,
      name = o.name,
      data = o.data,
      method = o.method,
      flags = o.flags,
      versionNeeded = o.versionNeeded,
      versionMadeBy = o.versionMadeBy,
      externalAttributes = o.externalAttributes,
      nameBytes = o.nameBytes,
      localNameBytes = o.localNameBytes,
      crc = o.crc,
      compressedSize = o.compressedSize,
      uncompressedSize = o.uncompressedSize,
      localCrc = o.localCrc,
      localCompressedSize = o.localCompressedSize,
      localUncompressedSize = o.localUncompressedSize,
      localMethod = o.localMethod,
      localFlags = o.localFlags,
      localVersionNeeded = o.localVersionNeeded,
      extra = o.extra,
      localExtra = o.localExtra,
      compressedData = o.compressedData,
      comment = o.comment,
      localOffset = o.localOffset;

  /// manifest, bundle, icon, signature or extra.
  String role;
  String name;
  Uint8List data;
  int method = 8;
  int flags = 0;
  int versionNeeded = 20;
  int versionMadeBy = 0x0314;
  int externalAttributes = unixRegularFile;
  List<int>? nameBytes;
  List<int>? localNameBytes;
  int? crc;
  int? compressedSize;
  int? uncompressedSize;
  int? localCrc;
  int? localCompressedSize;
  int? localUncompressedSize;
  int? localMethod;
  int? localFlags;
  int? localVersionNeeded;
  List<int> extra = const [];
  List<int> localExtra = const [];
  List<int>? compressedData;
  List<int> comment = const [];
  int? localOffset;

  ZipEntry toZip() => ZipEntry(
    name,
    data,
    method: method,
    flags: flags,
    versionNeeded: versionNeeded,
    versionMadeBy: versionMadeBy,
    externalAttributes: externalAttributes,
    nameBytes: nameBytes,
    localNameBytes: localNameBytes,
    crc: crc,
    compressedSize: compressedSize,
    uncompressedSize: uncompressedSize,
    localCrc: localCrc,
    localCompressedSize: localCompressedSize,
    localUncompressedSize: localUncompressedSize,
    localMethod: localMethod,
    localFlags: localFlags,
    localVersionNeeded: localVersionNeeded,
    extra: extra,
    localExtra: localExtra,
    compressedData: compressedData,
    comment: comment,
    localOffset: localOffset,
  );
}

/// A package under construction: entries plus the archive-level knobs of
/// `buildZip`.
class Build {
  Build(this.entries);

  List<E> entries;
  List<int> prefix = const [];
  List<int> suffix = const [];
  List<int> comment = const [];
  int? entryCount;
  int? centralSize;
  int? centralOffset;
  Set<int> dropFromCentral = {};
  int disk = 0;
  List<int> beforeEnd = const [];

  E? role(String role) {
    for (final e in entries) {
      if (e.role == role) return e;
    }
    return null;
  }

  int get dataTotal => entries.fold(0, (s, e) => s + e.data.length);

  Uint8List toBytes() => buildZip(
    [for (final e in entries) e.toZip()],
    prefix: prefix,
    suffix: suffix,
    comment: comment,
    entryCount: entryCount,
    centralSize: centralSize,
    centralOffset: centralOffset,
    dropFromCentral: dropFromCentral,
    disk: disk,
    beforeEnd: beforeEnd,
  );
}

/// A valid package the generators start from.
class BasePackage {
  BasePackage(
    this.label,
    this.entries,
    this.archive,
    this.manifest, {
    this.manifestFullyValid = true,
  });

  final String label;

  /// Entries in staging order (manifest, bundle, icon, signature).
  final List<E> entries;

  /// The original archive file (not rebuilt), or the rebuilt one.
  final Uint8List archive;

  /// The decoded manifest (always valid JSON for a valid base).
  final Map<String, Object?> manifest;

  /// Whether the manifest also passes the full validators.
  final bool manifestFullyValid;

  Build build() => Build([for (final e in entries) E.copy(e)]);
}

// ------------------------------------------------------- structural mutators

typedef _Mutator = Cert Function(Build b, Rng r);

final _zerosCache = <int, ({Uint8List data, Uint8List deflated, int crc})>{};

({Uint8List data, Uint8List deflated, int crc}) _zeros(int size) =>
    _zerosCache.putIfAbsent(size, () {
      final data = Uint8List(size);
      return (data: data, deflated: deflateRaw(data), crc: zipCrc32(data));
    });

const _forbiddenHeads = <List<int>>[
  [0x50, 0x4B, 0x03, 0x04],
  [0x50, 0x4B, 0x05, 0x06],
  [0x1F, 0x8B, 0x08],
  [0x42, 0x5A, 0x68],
  [0x7F, 0x45, 0x4C, 0x46],
  [0xCF, 0xFA, 0xED, 0xFE],
  [0xCA, 0xFE, 0xBA, 0xBE],
  [0x00, 0x61, 0x73, 0x6D],
  [0x28, 0xB5, 0x2F, 0xFD],
  [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C],
];

final List<String> _hostileNames = [
  '/plugin.js',
  '/etc/passwd',
  '../plugin.js',
  '../../outside.js',
  'a/../plugin.js',
  './plugin.js',
  'plugin.js/',
  'dir/',
  'a/b.js',
  r'a\b.js',
  r'..\x.js',
  r'C:\x.js',
  'c:x.js',
  'plugin.js:stream',
  'plug\u0000in.js',
  'plugin\u0001.js',
  'pl\u202Eugin.js',
  'pl\u200Bugin.js',
  '',
  '.',
  '..',
  '...',
  'pl\u00FCgin.js',
  'pl\u{1F600}gin.js',
  '\uFF30LUGIN.js',
  'plugin.js\u00A0',
  'PLUGIN.JS',
  'plugin.JS',
  'Manifest.json',
  'MANIFEST.JSON',
  'SIGNATURE',
  'nul.js',
  '-flag.js',
  '.hidden.js',
  'plugin.js ',
  ' plugin.js',
  'plugin.js.',
  'x' * 101,
  '${'a' * 65000}.js',
  '~/x.js',
  r'\\server\share\x.js',
  '__MACOSX/x.js',
  '%2e%2e/x.js',
  'plugin\n.js',
];

/// Bit numbers of the general purpose flags the reader refuses (all but 1, 2
/// the deflate options, and 11, UTF-8 names).
const _badFlagBits = [0, 3, 4, 5, 6, 7, 8, 9, 10, 12, 13, 14, 15];
const _badMethods = [
  1, 2, 3, 4, 5, 6, 7, 9, 10, 12, 14, 18, 19, 20, 93, 95, 96, 97, 98, 99, //
  255, 65535,
];

List<int> _tlv(int id, List<int> body) => [
  id & 0xFF,
  id >> 8,
  body.length & 0xFF,
  body.length >> 8,
  ...body,
];

/// A random entry; a detached dummy when earlier mutations removed them all
/// (only in combinations, whose oracle is unknown anyway).
E _anyEntry(Build b, Rng r) => b.entries.isEmpty
    ? E('extra', 'x.js', Uint8List(0))
    : b.entries[r.n(b.entries.length)];

int _wrong(int real, Rng r, int mod) {
  var v = real;
  while (v == real) {
    v = r.chance(0.5) ? (real + r.range(1, 1000)) % mod : r.n(mod);
  }
  return v;
}

final Map<String, (double, _Mutator)> structuralMutators = {
  'dup-name': (
    3,
    (b, r) {
      final e = E.copy(_anyEntry(b, r));
      b.entries.insert(r.n(b.entries.length + 1), e);
      return Cert.reject;
    },
  ),
  'dup-name-case': (
    2,
    (b, r) {
      final e = E.copy(_anyEntry(b, r));
      final swapped = e.name.split('').map((c) {
        final u = c.toUpperCase();
        return u == c ? c.toLowerCase() : u;
      }).join();
      if (swapped == e.name) {
        e.name = '${e.name}X';
      } else {
        e.name = swapped;
      }
      b.entries.add(e);
      return Cert.reject;
    },
  ),
  'bad-crc': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      e.crc = _wrong(zipCrc32(e.data), r, 1 << 32);
      return Cert.reject;
    },
  ),
  'bad-local-crc': (
    2,
    (b, r) {
      final e = _anyEntry(b, r);
      e.localCrc = _wrong(zipCrc32(e.data), r, 1 << 32);
      return Cert.reject;
    },
  ),
  'size-lie': (
    4,
    (b, r) {
      final e = _anyEntry(b, r);
      final v = r.pick<int>([
        0,
        e.data.length + r.range(1, 1000),
        max(0, e.data.length - r.range(1, 1000)),
        0xFFFFFFFE,
        0xFFFFFFFF,
        0x7FFFFFFF,
        0x80000000,
        e.data.length * 2 + 1,
      ]);
      if (v == e.data.length) return Cert.unknown;
      e.uncompressedSize = v;
      return Cert.reject;
    },
  ),
  'compressed-size-lie': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      final real = e.method == 8 ? deflateRaw(e.data).length : e.data.length;
      final v = r.pick<int>([
        0,
        real + r.range(1, 500),
        max(0, real - r.range(1, 5)),
        0xFFFFFFFF,
        0x7FFFFFFF,
      ]);
      if (v == real) return Cert.unknown;
      if (r.chance(0.5)) {
        e.compressedSize = v;
      } else {
        e.compressedSize = v;
        e.localCompressedSize = real; // central only
      }
      return Cert.reject;
    },
  ),
  'local-header-mismatch': (
    4,
    (b, r) {
      final e = _anyEntry(b, r);
      switch (r.n(6)) {
        case 0:
          e.localMethod = e.method == 8 ? 0 : 8;
        case 1:
          e.localFlags = e.flags ^ r.pick([0x800, 0x1, 0x8, 0x2]);
        case 2:
          e.localVersionNeeded = e.versionNeeded + r.range(1, 20);
        case 3:
          e.localNameBytes = utf8.encode('${e.name}x');
        case 4:
          e.localUncompressedSize = e.data.length + r.range(1, 99);
        default:
          e.localCompressedSize = r.range(0, 99999);
      }
      return Cert.reject;
    },
  ),
  'bad-method': (
    2,
    (b, r) {
      _anyEntry(b, r).method = r.pick(_badMethods);
      return Cert.reject;
    },
  ),
  'bad-flags': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      e.flags = (1 << r.pick(_badFlagBits)) | (r.chance(0.3) ? 0x800 : 0);
      return Cert.reject;
    },
  ),
  'extra-zip64': (
    2,
    (b, r) {
      final e = _anyEntry(b, r);
      final body = r.bytes(r.pick([8, 16, 24, 28]));
      e.extra = _tlv(0x0001, body);
      if (r.chance(0.5)) e.localExtra = e.extra;
      return Cert.reject;
    },
  ),
  'extra-aes': (
    1,
    (b, r) {
      final e = _anyEntry(b, r);
      e.extra = _tlv(0x9901, [2, 0, 0x41, 0x45, 3, 8, 0]);
      e.localExtra = e.extra;
      return Cert.reject;
    },
  ),
  'extra-random': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      e.extra = r.chance(0.5)
          ? _tlv(r.range(2, 0xFFFE), r.bytes(r.n(40)))
          : r.bytes(r.range(1, 40));
      if (r.chance(0.5)) e.localExtra = e.extra;
      return Cert.unknown;
    },
  ),
  'entry-comment': (
    2,
    (b, r) {
      _anyEntry(b, r).comment = r.bytes(r.range(1, 60));
      return Cert.reject;
    },
  ),
  'attributes': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      final v = r.pick<int>([
        unixSymlink,
        unixDirectory,
        unixFifo,
        0x08,
        0x10,
        0x6180 << 16,
        0x2180 << 16,
        0xC1A4 << 16,
      ]);
      e.externalAttributes = v;
      return Cert.reject;
    },
  ),
  'attributes-random': (
    1,
    (b, r) {
      _anyEntry(b, r).externalAttributes = r.n(1 << 32);
      return Cert.unknown;
    },
  ),
  'rename-hostile': (
    6,
    (b, r) {
      final e = _anyEntry(b, r);
      final name = r.pick(_hostileNames);
      e.name = name;
      return Cert.reject;
    },
  ),
  'name-bytes-invalid-utf8': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      final bytes = [...utf8.encode(e.name)];
      bytes.insert(
        r.n(bytes.length + 1),
        r.pick([0x80, 0xFF, 0xC0, 0xC1, 0xF5, 0xFE]),
      );
      if (r.chance(0.3)) bytes.addAll([0xED, 0xA0, 0x80]);
      e.nameBytes = bytes;
      e.flags |= r.chance(0.5) ? 0x800 : 0;
      return Cert.reject;
    },
  ),
  'deflate-option-flags': (
    1,
    (b, r) {
      for (final e in b.entries) {
        e.flags |= r.pick([2, 4, 6]);
      }
      return Cert.accept;
    },
  ),
  'utf8-flag-ascii': (
    1,
    (b, r) {
      _anyEntry(b, r).flags |= 0x800;
      return Cert.unknown;
    },
  ),
  'many-entries': (
    3,
    (b, r) {
      final count = r.pick<int>([1, 2, 5, 12, 13, 14, 16, 17, 40, 300, 3000]);
      for (var i = 0; i < count; i++) {
        b.entries.add(
          E('extra', 'f${r.text(3)}$i.js', r.bytes(r.n(8)))..method = 0,
        );
      }
      return Cert.reject;
    },
  ),
  'exactly-limit-entries': (
    1,
    (b, r) {
      // Fill up to the limit with unlisted names: refused (not in the
      // manifest), never accepted.
      var i = 0;
      while (b.entries.length < maxArchiveEntries) {
        b.entries.add(E('extra', 'pad${i++}.txt', r.bytes(3))..method = 0);
      }
      return Cert.reject;
    },
  ),
  'high-ratio-bundle': (
    3,
    (b, r) {
      final bundle = b.role('bundle');
      if (bundle == null) return Cert.unknown;
      final others = b.dataTotal - bundle.data.length;
      final size = r.pick<int>([
        65536,
        1 << 20,
        3 << 20,
        maxPackageBytes - others - 1,
        maxPackageBytes - others,
        maxPackageBytes - others + 1,
        maxPackageBytes - others + 4096,
        maxPackageBytes + (1 << 20),
      ]);
      if (size <= 0) return Cert.unknown;
      final z = _zeros(size);
      bundle
        ..data = z.data
        ..compressedData = z.deflated
        ..crc = z.crc
        ..method = 8;
      return size + others > maxPackageBytes ? Cert.reject : Cert.accept;
    },
  ),
  'big-stored-bundle': (
    1,
    (b, r) {
      final bundle = b.role('bundle');
      if (bundle == null) return Cert.unknown;
      final others = b.dataTotal - bundle.data.length;
      final size = r.pick<int>([
        1 << 20,
        maxPackageBytes - others,
        maxPackageBytes - others + 1,
      ]);
      bundle
        ..data = _filler(size, r)
        ..compressedData = null
        ..crc = null
        ..method = 0;
      return size + others > maxPackageBytes ? Cert.reject : Cert.accept;
    },
  ),
  'bomb-lie': (
    2,
    (b, r) {
      final e = _anyEntry(b, r);
      final z = _zeros(6 << 20);
      e
        ..compressedData = z.deflated
        ..method = 8
        ..uncompressedSize = r.pick([1, 100, e.data.length, 65536, 1 << 20])
        ..crc = r.n(1 << 32);
      return Cert.reject;
    },
  ),
  'declared-huge': (
    2,
    (b, r) {
      final e = _anyEntry(b, r);
      e.uncompressedSize = r.pick([
        maxPackageBytes + 1,
        maxPackageBytes * 2,
        1 << 30,
        0xFFFFFFF0,
      ]);
      return Cert.reject;
    },
  ),
  'bad-deflate': (
    3,
    (b, r) {
      final e = _anyEntry(b, r);
      if (e.data.isEmpty) return Cert.unknown;
      final real = deflateRaw(e.data);
      switch (r.n(5)) {
        case 0:
          e.compressedData = const [];
          e.method = 8;
          return Cert.reject;
        case 1:
          e.compressedData = real.sublist(
            0,
            real.length - r.range(1, min(3, real.length)),
          );
          e.method = 8;
          // The last byte of a stream always holds a bit of its final block.
          return Cert.reject;
        case 2:
          e.compressedData = r.bytes(r.range(1, 2000));
          e.method = 8;
          return Cert.unknown;
        case 3:
          final c = Uint8List.fromList(real);
          c[r.n(c.length)] ^= 1 << r.n(8);
          e.compressedData = c;
          e.method = 8;
          return Cert.unknown;
        default:
          e.compressedData = [...real, ...r.bytes(r.range(1, 20))];
          e.method = 8;
          return Cert.reject;
      }
    },
  ),
  'bundle-text': (
    4,
    (b, r) {
      final bundle = b.role('bundle');
      if (bundle == null) return Cert.unknown;
      bundle.data = Uint8List.fromList(
        utf8.encode('// ${r.text(r.n(2000))}\nglobalThis.plugin = {};\n'),
      );
      bundle.compressedData = null;
      bundle.crc = null;
      return Cert.accept;
    },
  ),
  'bundle-magic': (
    3,
    (b, r) {
      final bundle = b.role('bundle');
      if (bundle == null) return Cert.unknown;
      final head = r.pick(_forbiddenHeads);
      bundle
        ..data = Uint8List.fromList([...head, ...r.bytes(r.n(300))])
        ..compressedData = null
        ..crc = null;
      return Cert.reject;
    },
  ),
  'bundle-tar-magic': (
    1,
    (b, r) {
      final bundle = b.role('bundle');
      if (bundle == null) return Cert.unknown;
      final data = Uint8List(512)..fillRange(0, 512, 0x20);
      data.setRange(257, 262, ascii.encode('ustar'));
      bundle
        ..data = data
        ..compressedData = null
        ..crc = null;
      return Cert.reject;
    },
  ),
  'icon-wrong': (
    2,
    (b, r) {
      final icon = b.role('icon');
      if (icon == null) return Cert.unknown;
      icon
        ..data = Uint8List.fromList([0x5A, ...r.bytes(r.n(100))])
        ..compressedData = null
        ..crc = null;
      return Cert.reject;
    },
  ),
  'icon-oversized': (
    2,
    (b, r) {
      final icon = b.role('icon');
      if (icon == null) return Cert.unknown;
      final over = r.pick([maxIconBytes + 1, maxIconBytes + 5000]);
      final data = Uint8List(over);
      if (icon.name.endsWith('.png')) {
        data.setRange(0, 8, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      } else {
        data[0] = 0x3C;
      }
      icon
        ..data = data
        ..compressedData = null
        ..crc = null;
      return Cert.reject;
    },
  ),
  'icon-valid': (
    1,
    (b, r) {
      final icon = b.role('icon');
      if (icon == null) return Cert.unknown;
      final data = Uint8List.fromList(
        icon.name.endsWith('.png')
            ? [
                0x89,
                0x50,
                0x4E,
                0x47,
                0x0D,
                0x0A,
                0x1A,
                0x0A,
                ...r.bytes(r.n(500)),
              ]
            : utf8.encode('<svg>${r.text(r.n(300))}</svg>'),
      );
      icon
        ..data = data
        ..compressedData = null
        ..crc = null;
      return Cert.accept;
    },
  ),
  'signature-oversized': (
    2,
    (b, r) {
      final sig = b.role('signature');
      if (sig == null) return Cert.unknown;
      sig
        ..data = r.bytes(maxSignatureBytes + r.range(1, 4000))
        ..compressedData = null
        ..crc = null;
      return Cert.reject;
    },
  ),
  'signature-other': (
    2,
    (b, r) {
      final sig = b.role('signature');
      if (sig == null) return Cert.unknown;
      sig
        ..data = r.bytes(r.range(1, maxSignatureBytes))
        ..compressedData = null
        ..crc = null;
      // Random bytes may happen to start with an archive magic.
      return Cert.unknown;
    },
  ),
  'drop-entry': (
    4,
    (b, r) {
      final e = _anyEntry(b, r);
      b.entries.remove(e);
      return e.role == 'signature' ? Cert.accept : Cert.reject;
    },
  ),
  'shuffle-entries': (
    2,
    (b, r) {
      b.entries.shuffle(r.r);
      return Cert.unknown;
    },
  ),
  'overlap-offset': (
    3,
    (b, r) {
      if (b.entries.length < 2) return Cert.unknown;
      final i = r.range(1, b.entries.length - 1);
      b.entries[i].localOffset = r.pick([0, 1, 30, 100000, 0xFFFFFFFF]);
      return Cert.reject;
    },
  ),
  'first-offset': (
    1,
    (b, r) {
      if (b.entries.isEmpty) return Cert.noop;
      b.entries.first.localOffset = r.range(1, 5000);
      return Cert.reject;
    },
  ),
  'archive-prefix': (
    2,
    (b, r) {
      b.prefix = r.chance(0.5)
          ? r.bytes(r.range(1, 64))
          : [0x4D, 0x5A, ...r.bytes(30)];
      return Cert.reject;
    },
  ),
  'archive-suffix': (
    2,
    (b, r) {
      b.suffix = r.bytes(r.range(1, 100));
      return Cert.reject;
    },
  ),
  'archive-comment': (
    2,
    (b, r) {
      b.comment = r.bytes(r.range(1, 100));
      return Cert.reject;
    },
  ),
  'entry-count': (
    2,
    (b, r) {
      final real = b.entries.length;
      b.entryCount = r.pick([0, real + 1, real - 1, 65535, 0xFFFF, real + 100]);
      return b.entryCount == real ? Cert.unknown : Cert.reject;
    },
  ),
  'central-size': (
    2,
    (b, r) {
      b.centralSize = r.pick([0, 1, 22, 100000, 0xFFFFFFFF, r.n(5000)]);
      return Cert.unknown;
    },
  ),
  'central-offset': (
    2,
    (b, r) {
      b.centralOffset = r.pick([0, 1, 100000, 0xFFFFFFFF, r.n(5000)]);
      return Cert.unknown;
    },
  ),
  'hidden-entry': (
    2,
    (b, r) {
      if (b.entries.isEmpty) return Cert.unknown;
      b.dropFromCentral = {r.n(b.entries.length)};
      return Cert.reject;
    },
  ),
  'disk-number': (
    1,
    (b, r) {
      b.disk = r.range(1, 3);
      return Cert.reject;
    },
  ),
  'random-offset': (
    1,
    (b, r) {
      final e = _anyEntry(b, r);
      e.localOffset = r.n(1 << 20);
      return Cert.unknown;
    },
  ),
  'before-end': (
    2,
    (b, r) {
      b.beforeEnd = r.bytes(r.range(1, 64));
      return Cert.reject;
    },
  ),
  'version-needed': (
    2,
    (b, r) {
      _anyEntry(b, r).versionNeeded = r.pick([21, 30, 45, 63, 255, 0xFFFF]);
      return Cert.reject;
    },
  ),
  'version-made-by': (
    1,
    (b, r) {
      _anyEntry(b, r).versionMadeBy = r.n(0x10000);
      return Cert.unknown;
    },
  ),
  'stored-method': (
    3,
    (b, r) {
      final m = r.pick([0, 8]);
      for (final e in b.entries) {
        e
          ..method = m
          ..compressedData = null
          ..crc = null
          ..compressedSize = null
          ..uncompressedSize = null;
      }
      return Cert.accept;
    },
  ),
  'pretty-manifest': (
    3,
    (b, r) {
      final m = b.role('manifest');
      if (m == null) return Cert.unknown;
      final decoded = jsonDecode(utf8.decode(m.data));
      m
        ..data = Uint8List.fromList(
          utf8.encode(
            '${const JsonEncoder.withIndent('  ').convert(decoded)}\n',
          ),
        )
        ..compressedData = null
        ..crc = null;
      return Cert.accept;
    },
  ),
};

Uint8List _filler(int size, Rng r) {
  // Printable, non-magic content without a per-byte Random call.
  final out = Uint8List(size);
  final seed = r.range(0x30, 0x7A);
  for (var i = 0; i < size; i++) {
    out[i] = 0x30 + ((i * 7 + seed) % 40);
  }
  return out;
}

// ---------------------------------------------------------- manifest mutators

typedef Mani = ({Uint8List bytes, Cert cert});
typedef _ManiMutator = Mani Function(
  Uint8List bytes,
  Map<String, Object?> base,
  Rng r,
);

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

/// Inserts [text] before the last `}` of [bytes] (a new top-level member).
Uint8List _addMember(Uint8List bytes, String text) {
  final s = utf8.decode(bytes, allowMalformed: true);
  final end = s.lastIndexOf('}');
  if (end < 0) return _b('$s,$text');
  final head = s.substring(0, end).trimRight();
  if (head.endsWith('{')) {
    return _b('$head$text${s.substring(end)}');
  }
  return _b('$head,$text${s.substring(end)}');
}

Map<String, Object?> _decodeOr(Uint8List bytes, Map<String, Object?> base) {
  try {
    final v = jsonDecode(utf8.decode(bytes));
    if (v is Map<String, Object?>) {
      jsonEncode(v); // fails for Infinity and NaN that jsonDecode produced
      return v;
    }
  } on Object {
    // Fall through to the base.
  }
  return jsonDecode(jsonEncode(base)) as Map<String, Object?>;
}

Object? _randomValue(Rng r, [int depth = 0]) {
  switch (r.n(depth > 2 ? 6 : 8)) {
    case 0:
      return null;
    case 1:
      return r.chance(0.5);
    case 2:
      return r.pick<Object?>([0, 1, -1, 1 << 31, 1 << 53, -(1 << 53), 3.14]);
    case 3:
      return r.text(r.n(30));
    case 4:
      return r.pick(['', ' ', '\u0000', '\u202E', '\u{1F600}', 'é', 'a' * 500]);
    case 5:
      return r.pick<Object?>([1e308, -1e308, 5e-324, 1.5e300, 0.1]);
    case 6:
      return [for (var i = 0; i < r.n(5); i++) _randomValue(r, depth + 1)];
    default:
      return {
        for (var i = 0; i < r.n(4); i++) 'k$i': _randomValue(r, depth + 1),
      };
  }
}

/// A random path (list of keys and indexes) into [v].
List<Object> _randomPath(Object? v, Rng r) {
  final path = <Object>[];
  var cur = v;
  while (true) {
    if (cur is Map<String, Object?> && cur.isNotEmpty && r.chance(0.8)) {
      final k = r.pick(cur.keys.toList());
      path.add(k);
      cur = cur[k];
    } else if (cur is List<Object?> && cur.isNotEmpty && r.chance(0.8)) {
      final i = r.n(cur.length);
      path.add(i);
      cur = cur[i];
    } else {
      return path;
    }
  }
}

void _setAt(
  Object? root,
  List<Object> path,
  Object? value, {
  bool remove = false,
}) {
  var cur = root;
  for (var i = 0; i < path.length - 1; i++) {
    final k = path[i];
    cur = cur is Map ? cur[k] : (cur as List)[k as int];
  }
  final last = path.last;
  if (cur is Map) {
    if (remove) {
      cur.remove(last);
    } else {
      cur[last as String] = value;
    }
  } else if (cur is List) {
    if (remove) {
      cur.removeAt(last as int);
    } else {
      cur[last as int] = value;
    }
  }
}

String _dupEscaped(String key, Rng r) {
  // The same key spelled with \u escapes for some characters.
  final b = StringBuffer();
  for (final c in key.codeUnits) {
    if (r.chance(0.5)) {
      b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
    } else {
      b.writeCharCode(c);
    }
  }
  return b.toString();
}

final Map<String, (double, _ManiMutator)> manifestMutators = {
  'm-pretty': (
    2,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final text = r.chance(0.5)
          ? const JsonEncoder.withIndent('  ').convert(v)
          : const JsonEncoder.withIndent('\t')
                .convert(v)
                .replaceAll('\n', '\r\n');
      return (bytes: _b('$text\n'), cert: Cert.accept);
    },
  ),
  'm-reorder': (
    1,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final keys = v.keys.toList()..shuffle(r.r);
      return (
        bytes: _b(jsonEncode({for (final k in keys) k: v[k]})),
        cert: Cert.accept,
      );
    },
  ),
  'm-bom': (
    2,
    (bytes, base, r) => (
      bytes: Uint8List.fromList([0xEF, 0xBB, 0xBF, ...bytes]),
      cert: Cert.reject,
    ),
  ),
  'm-bad-utf8': (
    4,
    (bytes, base, r) {
      final seq = r.pick<List<int>>([
        [0xC0, 0x80],
        [0xC0, 0xAF],
        [0xC1, 0xBF],
        [0xED, 0xA0, 0x80],
        [0xED, 0xBF, 0xBF],
        [0xF4, 0x90, 0x80, 0x80],
        [0xF5, 0x80, 0x80, 0x80],
        [0xFF],
        [0xFE],
        [0x80],
        [0xE2, 0x82],
        [0xF0, 0x9F, 0x98],
        [0xE0, 0x80, 0x80],
      ]);
      final at = r.n(bytes.length + 1);
      return (
        bytes: Uint8List.fromList([
          ...bytes.sublist(0, at),
          ...seq,
          ...bytes.sublist(at),
        ]),
        cert: Cert.reject,
      );
    },
  ),
  'm-dup-key': (
    5,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      if (v.isEmpty) return (bytes: bytes, cert: Cert.noop);
      final key = r.pick(v.keys.toList());
      final spelled = r.chance(0.4) ? _dupEscaped(key, r) : key;
      final value = r.chance(0.5)
          ? jsonEncode(v[key])
          : jsonEncode(_randomValue(r));
      return (
        bytes: _addMember(_b(jsonEncode(v)), '"$spelled":$value'),
        cert: Cert.reject,
      );
    },
  ),
  'm-dup-key-nested': (
    3,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final objects = <String>[
        for (final e in v.entries)
          if (e.value is Map<String, Object?> &&
              (e.value as Map<String, Object?>).isNotEmpty)
            e.key,
      ];
      if (objects.isEmpty) {
        return (bytes: bytes, cert: Cert.noop);
      }
      final outer = r.pick(objects);
      final inner = v[outer] as Map<String, Object?>;
      final k = r.pick(inner.keys.toList());
      final text = StringBuffer('{');
      var first = true;
      for (final e in v.entries) {
        if (!first) text.write(',');
        first = false;
        if (e.key == outer) {
          final body = jsonEncode(inner);
          text.write(
            '${jsonEncode(e.key)}:${body.substring(0, body.length - 1)},${jsonEncode(k)}:${jsonEncode(_randomValue(r))}}',
          );
        } else {
          text.write('${jsonEncode(e.key)}:${jsonEncode(e.value)}');
        }
      }
      text.write('}');
      return (bytes: _b(text.toString()), cert: Cert.reject);
    },
  ),
  'm-comment': (
    2,
    (bytes, base, r) => (
      bytes: r.chance(0.5)
          ? Uint8List.fromList([..._b('/* c */'), ...bytes])
          : Uint8List.fromList([...bytes, ..._b('\n// end')]),
      cert: Cert.reject,
    ),
  ),
  'm-trailing-comma': (
    2,
    (bytes, base, r) {
      final s = utf8.decode(bytes, allowMalformed: true).trimRight();
      return (
        bytes: _b(
          s.endsWith('}') ? '${s.substring(0, s.length - 1)},}' : '$s,',
        ),
        cert: Cert.reject,
      );
    },
  ),
  'm-trailing-garbage': (
    2,
    (bytes, base, r) => (
      bytes: Uint8List.fromList([
        ...bytes,
        ..._b(
          r.pick([
            ' x',
            '}',
            '{}',
            ',',
            '\u0000',
            ' 1',
            '"',
            '[]',
            '\n{"a":1}',
          ]),
        ),
      ]),
      cert: Cert.reject,
    ),
  ),
  'm-leading-garbage': (
    1,
    (bytes, base, r) => (
      bytes: Uint8List.fromList([
        ..._b(r.pick(['x', ',', ')]', '\u0000'])),
        ...bytes,
      ]),
      cert: Cert.reject,
    ),
  ),
  'm-single-quotes': (
    1,
    (bytes, base, r) => (
      bytes: _b(
        utf8.decode(bytes, allowMalformed: true).replaceFirst('"', "'"),
      ),
      cert: Cert.reject,
    ),
  ),
  'm-number-literal': (
    5,
    (bytes, base, r) {
      final bad = r.chance(0.7);
      final lit = bad
          ? r.pick([
              '1e999',
              '-1e999',
              '9007199254740992',
              '-9007199254740992',
              '123456789012345678901234567890',
              '1.7976931348623157e309',
              '01',
              '-01',
              '+1',
              '.5',
              '1.',
              '-',
              '0x10',
              'NaN',
              'Infinity',
              '-Infinity',
              '1e',
              '1e+',
              '00',
              '--1',
              '1_000',
              '9223372036854775808',
              '18446744073709551616',
              '1E999999999',
            ])
          : r.pick([
              '9007199254740991',
              '-9007199254740991',
              '0',
              '-0',
              '1E5',
              '1e-5',
              '0.1',
              '1.0',
              '5e-324',
              '1e-400',
              '-0.0',
              '1.7976931348623157e308',
              '0e0',
              '10E+2',
            ]);
      return (
        bytes: _addMember(bytes, '"zz":$lit'),
        cert: bad ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'm-deep-arrays': (
    4,
    (bytes, base, r) {
      final d = r.pick([29, 30, 31, 32, 33, 34, 40, 100, 1000, 100000]);
      return (
        bytes: _addMember(bytes, '"zz":${'[' * d}${']' * d}'),
        cert: d + 1 > 32 ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'm-deep-objects': (
    3,
    (bytes, base, r) {
      final d = r.pick([29, 30, 31, 32, 33, 40, 500, 20000]);
      return (
        bytes: _addMember(bytes, '"zz":${'{"a":' * d}1${'}' * d}'),
        cert: d + 1 > 32 ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'm-deep-unterminated': (
    2,
    (bytes, base, r) => (
      bytes: _b('{"zz":${'[' * r.pick([100, 5000, 120000])}'),
      cert: Cert.reject,
    ),
  ),
  'm-size-boundary': (
    3,
    (bytes, base, r) {
      final target = r.pick([262143, 262144, 262145, 262146, 300000]);
      final s = utf8.decode(bytes, allowMalformed: true);
      if (utf8.encode(s).length >= target) {
        return (bytes: bytes, cert: Cert.unknown);
      }
      final padded = Uint8List(target)..fillRange(0, target, 0x20);
      final raw = utf8.encode(s);
      padded.setRange(0, raw.length, raw);
      return (
        bytes: padded,
        cert: target > 262144 ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'm-big-string': (
    2,
    (bytes, base, r) {
      final n = r.pick([1000, 100000, 250000, 400000]);
      return (
        bytes: _addMember(bytes, '"zz":"${'a' * n}"'),
        cert: n > 262144 ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'm-many-members': (
    2,
    (bytes, base, r) {
      final n = r.pick([100, 5000, 20000]);
      final b = StringBuffer();
      for (var i = 0; i < n; i++) {
        if (i > 0) b.write(',');
        b.write('"m$i":$i');
      }
      return (bytes: _addMember(bytes, b.toString()), cert: Cert.unknown);
    },
  ),
  'm-big-array': (
    2,
    (bytes, base, r) => (
      bytes: _addMember(
        bytes,
        '"zz":[${List.filled(r.pick([1000, 50000, 120000]), '1').join(',')}]',
      ),
      cert: Cert.unknown,
    ),
  ),
  'm-lone-surrogate': (
    2,
    (bytes, base, r) => (
      bytes: _addMember(
        bytes,
        '"zz":"${r.pick([r'\ud800', r'\udbff', r'\udc00', r'\udfff', r'\ud800x', r'\ud800\ud800', r'\udc00\ud800'])}"',
      ),
      cert: Cert.reject,
    ),
  ),
  'm-surrogate-pair': (
    1,
    (bytes, base, r) => (
      bytes: _addMember(bytes, r'"zz":"\ud83d\ude00 \u0000 \u00e9"'),
      cert: Cert.unknown,
    ),
  ),
  'm-raw-control': (
    2,
    (bytes, base, r) {
      final text = utf8.decode(_addMember(bytes, '"zz":"Aq"'));
      final c = String.fromCharCode(
        r.pick([0x00, 0x01, 0x08, 0x09, 0x0A, 0x0D, 0x1F]),
      );
      return (bytes: _b(text.replaceFirst('Aq', 'A${c}q')), cert: Cert.reject);
    },
  ),
  'm-bad-escape': (
    2,
    (bytes, base, r) => (
      bytes: _addMember(
        bytes,
        '"zz":"${r.pick([r'\q', r'\u12', r'\x41', r'\u12G4', '\\', r'\U0041', r"\'"])}"',
      ),
      cert: Cert.reject,
    ),
  ),
  'm-odd-whitespace': (
    2,
    (bytes, base, r) {
      final s = utf8.decode(bytes, allowMalformed: true);
      final ws = r.pick([
        '\u00A0',
        '\u2028',
        '\u3000',
        '\u000B',
        '\u000C',
        '\u0000',
        '\u0085',
      ]);
      return (bytes: _b('$ws$s'), cert: Cert.reject);
    },
  ),
  'm-toplevel': (
    3,
    (bytes, base, r) => (
      bytes: _b(
        r.pick([
          '[]',
          '"x"',
          '1',
          'null',
          'true',
          '',
          '   ',
          '{',
          '}',
          '{"a":}',
          '{"a"}',
          '{1:2}',
          '[{}]',
          '{"a":1,}',
          '{"a":1 "b":2}',
          '\u0000',
        ]),
      ),
      cert: Cert.reject,
    ),
  ),
  'm-type-swap': (
    5,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final path = _randomPath(v, r);
      if (path.isEmpty) return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
      _setAt(v, path, _randomValue(r));
      return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
    },
  ),
  'm-delete-field': (
    3,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final path = _randomPath(v, r);
      if (path.isEmpty) return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
      _setAt(v, path, null, remove: true);
      return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
    },
  ),
  'm-unknown-field': (
    3,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      v[r.pick([
        'zz',
        '__proto__',
        'constructor',
        'toString',
        '',
        ' ',
        'x' * 300,
        '\u202E',
        'a.b',
        r'$ref',
      ])] = _randomValue(
        r,
      );
      return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
    },
  ),
  'm-extreme-strings': (
    4,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final path = _randomPath(v, r);
      if (path.isEmpty) return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
      _setAt(
        v,
        path,
        r.pick<Object?>([
          'x' * r.pick([41, 101, 301, 501, 1025, 100000]),
          '\u202Eevil',
          'a\u0000b',
          '\u{1F600}' * r.range(1, 120),
          'e\u0301' * 60,
          '999999999999999999999.0.0',
          '01.2.3',
          '1.2.3-${'a' * 300}',
          '-1',
          '',
          ' ',
          '../../x',
          'https://${'a' * 300}.example',
          '*.com',
          'ＥＸＡＭＰＬＥ.com',
        ]),
      );
      return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
    },
  ),
  'm-extreme-numbers': (
    3,
    (bytes, base, r) {
      final v = _decodeOr(bytes, base);
      final path = _randomPath(v, r);
      if (path.isEmpty) return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
      _setAt(
        v,
        path,
        r.pick<Object?>([
          0,
          -1,
          1 << 31,
          (1 << 32) - 1,
          1 << 53,
          (1 << 53) - 1,
          -(1 << 53),
          0x7FFFFFFFFFFFFFFF,
          1e300,
          -1e300,
          5e-324,
          0.5,
          2.5e-7,
        ]),
      );
      return (bytes: _b(jsonEncode(v)), cert: Cert.unknown);
    },
  ),
  'm-byte-flip': (
    4,
    (bytes, base, r) {
      final out = Uint8List.fromList(bytes);
      if (out.isEmpty) return (bytes: out, cert: Cert.unknown);
      for (var i = 0; i < r.range(1, 4); i++) {
        out[r.n(out.length)] ^= 1 << r.n(8);
      }
      return (bytes: out, cert: Cert.unknown);
    },
  ),
  'm-truncate': (
    2,
    (bytes, base, r) =>
        (bytes: bytes.sublist(0, r.n(bytes.length + 1)), cert: Cert.unknown),
  ),
  'm-insert-delete': (
    3,
    (bytes, base, r) {
      final out = [...bytes];
      final at = r.n(out.length + 1);
      if (r.chance(0.5) || at >= out.length) {
        out.insertAll(at, r.bytes(r.range(1, 8)));
      } else {
        out.removeRange(at, min(out.length, at + r.range(1, 20)));
      }
      return (bytes: Uint8List.fromList(out), cert: Cert.unknown);
    },
  ),
  'm-token-swap': (
    3,
    (bytes, base, r) {
      final s = utf8.decode(bytes, allowMalformed: true);
      final tokens = ['{', '}', '[', ']', ',', ':', '"', 'null', 'true', '\\'];
      if (s.isEmpty) return (bytes: bytes, cert: Cert.unknown);
      final at = r.n(s.length);
      return (
        bytes: _b(s.substring(0, at) + r.pick(tokens) + s.substring(at + 1)),
        cert: Cert.unknown,
      );
    },
  ),
};

/// Applies one to three weighted manifest mutations to [base].
({Uint8List bytes, Cert cert, List<String> kinds}) mutateManifest(
  Map<String, Object?> base,
  Rng r, {
  int? count,
}) {
  var bytes = _b(jsonEncode(base));
  final names = manifestMutators.keys.toList();
  final weights = [for (final n in names) manifestMutators[n]!.$1];
  final certs = <Cert>[];
  final kinds = <String>[];
  final k = count ?? r.pick<int>([1, 1, 1, 2, 3]);
  for (var i = 0; i < k; i++) {
    final name = names[r.weighted(weights)];
    final m = manifestMutators[name]!.$2(bytes, base, r);
    bytes = m.bytes;
    certs.add(m.cert);
    kinds.add(m.cert == Cert.noop ? '$name$noopNote' : name);
  }
  return (bytes: bytes, cert: combine(certs), kinds: kinds);
}

// ------------------------------------------------------- byte-level mutators

typedef ByteMut = ({Uint8List bytes, Cert cert});

Uint8List _patch(Uint8List a, int at, List<int> v) {
  final out = Uint8List.fromList(a);
  for (var i = 0; i < v.length && at + i < out.length; i++) {
    out[at + i] = v[i];
  }
  return out;
}

List<int> _find(Uint8List a, List<int> sig) {
  final hits = <int>[];
  for (var i = 0; i + sig.length <= a.length; i++) {
    var ok = true;
    for (var j = 0; j < sig.length; j++) {
      if (a[i + j] != sig[j]) {
        ok = false;
        break;
      }
    }
    if (ok) hits.add(i);
  }
  return hits;
}

List<int> _le(int v, int n) => [
  for (var i = 0; i < n; i++) (v >> (8 * i)) & 0xFF,
];

/// Byte-level mutators on a finished archive. [valid]: the input is a package
/// the reader must accept (so a truncation or an append is certainly refused).
final Map<
  String,
  (double, ByteMut Function(Uint8List a, bool valid, Rng r, Uint8List other))
>
byteMutators = {
  'bit-flip': (
    5,
    (a, valid, r, other) {
      if (a.isEmpty) return (bytes: a, cert: Cert.unknown);
      final out = Uint8List.fromList(a);
      for (var i = 0; i < r.pick([1, 1, 1, 2, 5, 20]); i++) {
        out[r.n(out.length)] ^= 1 << r.n(8);
      }
      return (bytes: out, cert: Cert.unknown);
    },
  ),
  'header-bit-flip': (
    5,
    (a, valid, r, other) {
      // Flips concentrated in the headers, where the rules live.
      if (a.length < 30) return (bytes: a, cert: Cert.unknown);
      final out = Uint8List.fromList(a);
      final heads = [
        ..._find(a, [0x50, 0x4B, 3, 4]),
        ..._find(a, [0x50, 0x4B, 1, 2]),
        ..._find(a, [0x50, 0x4B, 5, 6]),
      ];
      if (heads.isEmpty) return (bytes: a, cert: Cert.unknown);
      final at = r.pick(heads) + r.n(46);
      if (at < out.length) out[at] ^= 1 << r.n(8);
      return (bytes: out, cert: Cert.unknown);
    },
  ),
  'set-byte': (
    3,
    (a, valid, r, other) {
      if (a.isEmpty) return (bytes: a, cert: Cert.unknown);
      return (
        bytes: _patch(a, r.n(a.length), [
          r.pick([0, 0xFF, 0x50, 0x4B, 0x7F, 0x80, r.n(256)]),
        ]),
        cert: Cert.unknown,
      );
    },
  ),
  'truncate': (
    5,
    (a, valid, r, other) {
      if (a.isEmpty) return (bytes: a, cert: Cert.unknown);
      final cut = r.pick<int>([
        r.n(a.length),
        a.length - 1,
        a.length - r.range(1, 30),
        a.length ~/ 2,
        0,
        1,
        4,
      ]);
      final len = cut.clamp(0, a.length - 1);
      return (
        bytes: a.sublist(0, len),
        cert: valid ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'insert-random': (
    3,
    (a, valid, r, other) {
      final at = r.n(a.length + 1);
      return (
        bytes: Uint8List.fromList([
          ...a.sublist(0, at),
          ...r.bytes(r.range(1, 40)),
          ...a.sublist(at),
        ]),
        cert: valid ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'delete-range': (
    3,
    (a, valid, r, other) {
      if (a.length < 2) return (bytes: a, cert: Cert.unknown);
      final at = r.n(a.length - 1);
      final end = min(a.length, at + r.range(1, 200));
      return (
        bytes: Uint8List.fromList([...a.sublist(0, at), ...a.sublist(end)]),
        cert: valid ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'duplicate-range': (
    3,
    (a, valid, r, other) {
      if (a.length < 2) return (bytes: a, cert: Cert.unknown);
      final at = r.n(a.length - 1);
      final end = min(a.length, at + r.range(1, 300));
      return (
        bytes: Uint8List.fromList([
          ...a.sublist(0, end),
          ...a.sublist(at, end),
          ...a.sublist(end),
        ]),
        cert: valid ? Cert.reject : Cert.unknown,
      );
    },
  ),
  'fill-run': (
    2,
    (a, valid, r, other) {
      if (a.isEmpty) return (bytes: a, cert: Cert.unknown);
      final at = r.n(a.length);
      final len = r.range(1, 64);
      final out = Uint8List.fromList(a);
      final v = r.pick([0, 0xFF, 0x41]);
      for (var i = at; i < min(out.length, at + len); i++) {
        out[i] = v;
      }
      return (bytes: out, cert: Cert.unknown);
    },
  ),
  'splice-two': (
    3,
    (a, valid, r, other) {
      final x = r.n(a.length + 1);
      final y = r.n(other.length + 1);
      return (
        bytes: Uint8List.fromList([...a.sublist(0, x), ...other.sublist(y)]),
        cert: Cert.unknown,
      );
    },
  ),
  'append-garbage': (
    2,
    (a, valid, r, other) => (
      bytes: Uint8List.fromList([...a, ...r.bytes(r.range(1, 100))]),
      cert: valid ? Cert.reject : Cert.unknown,
    ),
  ),
  'append-second-archive': (
    1,
    (a, valid, r, other) => (
      bytes: Uint8List.fromList([...a, ...other]),
      cert: valid ? Cert.reject : Cert.unknown,
    ),
  ),
  'prepend-garbage': (
    2,
    (a, valid, r, other) => (
      bytes: Uint8List.fromList([...r.bytes(r.range(1, 100)), ...a]),
      cert: valid ? Cert.reject : Cert.unknown,
    ),
  ),
  'sprinkle-signatures': (
    2,
    (a, valid, r, other) {
      var out = a;
      for (var i = 0; i < r.range(1, 4) && out.isNotEmpty; i++) {
        out = _patch(
          out,
          r.n(out.length),
          r.pick([
            [0x50, 0x4B, 3, 4],
            [0x50, 0x4B, 1, 2],
            [0x50, 0x4B, 5, 6],
            [0x50, 0x4B, 6, 6],
            [0x50, 0x4B, 7, 8],
          ]),
        );
      }
      return (bytes: out, cert: Cert.unknown);
    },
  ),
  'eocd-fields': (
    4,
    (a, valid, r, other) {
      final hits = _find(a, [0x50, 0x4B, 5, 6]);
      if (hits.isEmpty) return (bytes: a, cert: Cert.unknown);
      final e = hits.last;
      final field = r.pick([4, 6, 8, 10, 12, 16, 20]);
      final width = field >= 12 && field != 20 ? 4 : 2;
      final v = r.pick<int>([
        0,
        1,
        0xFFFF,
        0xFFFFFFFF,
        0x7FFFFFFF,
        r.n(1 << 16),
        r.n(1 << 32),
      ]);
      return (bytes: _patch(a, e + field, _le(v, width)), cert: Cert.unknown);
    },
  ),
  'central-fields': (
    6,
    (a, valid, r, other) {
      final hits = _find(a, [0x50, 0x4B, 1, 2]);
      if (hits.isEmpty) return (bytes: a, cert: Cert.unknown);
      final at = r.pick(hits);
      final (off, width) = r.pick<(int, int)>([
        (4, 2),
        (6, 2),
        (8, 2),
        (10, 2),
        (12, 2),
        (14, 2),
        (16, 4),
        (20, 4),
        (24, 4),
        (28, 2),
        (30, 2),
        (32, 2),
        (34, 2),
        (36, 2),
        (38, 4),
        (42, 4),
      ]);
      final v = r.pick<int>([
        0,
        1,
        0xFFFF,
        0xFFFFFFFF,
        0x7FFFFFFF,
        0x80000000,
        r.n(1 << 16),
        r.n(1 << 32),
      ]);
      return (bytes: _patch(a, at + off, _le(v, width)), cert: Cert.unknown);
    },
  ),
  'local-fields': (
    6,
    (a, valid, r, other) {
      final hits = _find(a, [0x50, 0x4B, 3, 4]);
      if (hits.isEmpty) return (bytes: a, cert: Cert.unknown);
      final at = r.pick(hits);
      final (off, width) = r.pick<(int, int)>([
        (4, 2),
        (6, 2),
        (8, 2),
        (10, 2),
        (12, 2),
        (14, 4),
        (18, 4),
        (22, 4),
        (26, 2),
        (28, 2),
      ]);
      final v = r.pick<int>([
        0,
        1,
        0xFFFF,
        0xFFFFFFFF,
        0x7FFFFFFF,
        0x80000000,
        r.n(1 << 16),
        r.n(1 << 32),
      ]);
      return (bytes: _patch(a, at + off, _le(v, width)), cert: Cert.unknown);
    },
  ),
};

/// Whole-file garbage that has nothing to do with a package.
Uint8List garbage(Rng r) {
  switch (r.n(7)) {
    case 0:
      return Uint8List(0);
    case 1:
      return r.bytes(r.range(1, 4096));
    case 2:
      return Uint8List.fromList([
        0x50,
        0x4B,
        3,
        4,
        ...r.bytes(r.range(0, 200)),
      ]);
    case 3:
      return Uint8List(r.range(1, 5000));
    case 4:
      return Uint8List(r.range(1, 5000))..fillRange(0, 1, 0xFF);
    case 5:
      // An empty archive: only the end record.
      return Uint8List.fromList([0x50, 0x4B, 5, 6, ...List.filled(18, 0)]);
    default:
      return Uint8List.fromList([
        ...List.filled(r.range(1, 40), 0x50),
        0x4B,
        ...r.bytes(r.range(0, 60)),
        0x50,
        0x4B,
        5,
        6,
        ...r.bytes(18),
      ]);
  }
}
