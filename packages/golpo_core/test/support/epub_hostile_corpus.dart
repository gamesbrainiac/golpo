/// The hostile EPUB archive corpus of the archive guard (add-companion-texts
/// task 1.4), built in memory with the zip fixture writer and a few byte
/// patches: nothing large is stored on disk and no binary fixture is needed.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import 'import_test_file_systems.dart';
import 'zip_fixtures.dart';

const _container = '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';

const _opf = '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">golpo-guard-test</dc:identifier>
    <dc:title>Guard Test</dc:title>
    <dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="chapter1.xhtml" media-type="application/xhtml+xml"/>
    <item id="css" href="style.css" media-type="text/css"/>
  </manifest>
  <spine><itemref idref="c1"/></spine>
</package>
''';

const _nav = '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<head><title>Contents</title></head>
<body><nav epub:type="toc"><ol><li><a href="chapter1.xhtml">One</a></li></ol></nav></body>
</html>
''';

const _chapter = '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>One</title><link rel="stylesheet" href="style.css"/></head>
<body><h1>One</h1><p>A short chapter written for the archive guard tests.</p></body>
</html>
''';

/// The archive paths of [minimalEpubEntries], all of which are extracted.
const minimalEpubNames = [
  'mimetype',
  'META-INF/container.xml',
  'OEBPS/content.opf',
  'OEBPS/nav.xhtml',
  'OEBPS/chapter1.xhtml',
  'OEBPS/style.css',
];

/// The entries of a minimal valid EPUB 3: a stored `mimetype` first, the
/// container, package document, navigation document, one chapter and a
/// style sheet, plus two folder entries.
List<ZipFixtureEntry> minimalEpubEntries({int flags = 0}) => [
  ZipFixtureEntry(
    'mimetype',
    ascii.encode('application/epub+zip'),
    method: 0,
    flags: flags,
  ),
  ZipFixtureEntry.folder('META-INF/'),
  ZipFixtureEntry(
    'META-INF/container.xml',
    utf8.encode(_container),
    flags: flags,
  ),
  ZipFixtureEntry.folder('OEBPS/'),
  ZipFixtureEntry('OEBPS/content.opf', utf8.encode(_opf), flags: flags),
  ZipFixtureEntry('OEBPS/nav.xhtml', utf8.encode(_nav), flags: flags),
  ZipFixtureEntry('OEBPS/chapter1.xhtml', utf8.encode(_chapter), flags: flags),
  ZipFixtureEntry(
    'OEBPS/style.css',
    utf8.encode('p { margin: 0; }'),
    flags: flags,
  ),
];

/// A minimal valid EPUB with [extra] entries after its own.
Uint8List minimalEpub([List<ZipFixtureEntry> extra = const []]) =>
    buildZip([...minimalEpubEntries(), ...extra]);

/// A minimal EPUB whose entry [index] of [minimalEpubEntries] (2 is the
/// container, 4 the package document, 6 the chapter) holds [xml] instead.
Uint8List epubWithEntryReplaced(int index, String xml) {
  final entries = minimalEpubEntries();
  final name = String.fromCharCodes(entries[index].nameBytes);
  entries[index] = ZipFixtureEntry(name, utf8.encode(xml));
  return buildZip(entries);
}

/// A chapter declaring recursive (billion laughs) XML entities.
const recursiveEntitiesChapter = '''
<?xml version="1.0"?>
<!DOCTYPE html [
  <!ENTITY a "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa">
  <!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">
  <!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">
  <!ENTITY d "&c;&c;&c;&c;&c;&c;&c;&c;&c;&c;">
  <!ENTITY e "&d;&d;&d;&d;&d;&d;&d;&d;&d;&d;">
]>
<html xmlns="http://www.w3.org/1999/xhtml"><body><p>&e;&e;&e;&e;</p></body></html>
''';

/// One hostile archive and the problem the guard must report.
final class HostileEpub {
  const HostileEpub(this.label, this.bytes, this.problem);

  final String label;
  final Uint8List bytes;
  final EpubArchiveProblem problem;

  @override
  String toString() => label;
}

/// A minimal EPUB with one more entry named [name].
Uint8List epubWithEntryNamed(Object name, {List<int>? data}) =>
    minimalEpub([ZipFixtureEntry(name, data ?? utf8.encode('<html/>'))]);

/// An EPUB whose entries declare more than [megabytes] MiB in all, each
/// within the per-entry limit and the ratio cap. The declared data is not
/// in the archive: the guard must refuse on the declaration alone.
Uint8List epubDeclaringExpansion(int megabytes) {
  const entryBytes = 45 * 1024 * 1024;
  final count = megabytes * 1024 * 1024 ~/ entryBytes + 1;
  return minimalEpub([
    for (var i = 0; i < count; i++)
      ZipFixtureEntry(
        'OEBPS/part$i.xhtml',
        utf8.encode('<html/>'),
        declaredSize: entryBytes,
        declaredCompressedSize: entryBytes ~/ 100,
      ),
  ]);
}

/// An EPUB with a chapter of [bytes] zero bytes, deflated: an honest entry
/// whose compression ratio is near deflate's maximum of 1032.
Uint8List epubWithHighRatioEntry({int bytes = 2 * 1024 * 1024}) =>
    minimalEpub([ZipFixtureEntry('OEBPS/bomb.xhtml', Uint8List(bytes))]);

/// The compression ratio of the deflated entry named [name] in [zip].
double entryRatio(Uint8List zip, String name) {
  for (final record in centralRecordOffsets(zip)) {
    final d = ByteData.sublistView(zip);
    final n = d.getUint16(record + 28, Endian.little);
    if (utf8.decode(zip.sublist(record + 46, record + 46 + n)) == name) {
      return d.getUint32(record + 24, Endian.little) /
          d.getUint32(record + 20, Endian.little);
    }
  }
  throw ArgumentError.value(name, 'name', 'not in the archive');
}

/// Offsets of the central directory records of [zip] (end record without a
/// comment).
List<int> centralRecordOffsets(Uint8List zip) {
  final d = ByteData.sublistView(zip);
  final eocd = zip.length - 22;
  final count = d.getUint16(eocd + 10, Endian.little);
  var at = d.getUint32(eocd + 16, Endian.little);
  return [
    for (var i = 0; i < count; i++)
      () {
        final here = at;
        at +=
            46 +
            d.getUint16(at + 28, Endian.little) +
            d.getUint16(at + 30, Endian.little) +
            d.getUint16(at + 32, Endian.little);
        return here;
      }(),
  ];
}

Uint8List _patch(Uint8List zip, void Function(ByteData d) change) {
  final copy = Uint8List.fromList(zip);
  change(ByteData.sublistView(copy));
  return copy;
}

/// [zip] with [prefix] bytes in front and every offset moved accordingly.
Uint8List _withPrefix(Uint8List zip, List<int> prefix) {
  final records = centralRecordOffsets(zip);
  final shifted = Uint8List.fromList([...prefix, ...zip]);
  final d = ByteData.sublistView(shifted);
  for (final r in records) {
    final at = prefix.length + r + 42;
    d.setUint32(
      at,
      d.getUint32(at, Endian.little) + prefix.length,
      Endian.little,
    );
  }
  final eocd = shifted.length - 22 + 16;
  d.setUint32(
    eocd,
    d.getUint32(eocd, Endian.little) + prefix.length,
    Endian.little,
  );
  return shifted;
}

/// [zip] with [bytes] inserted between the central directory and the end
/// record.
Uint8List _beforeEndRecord(Uint8List zip, List<int> bytes) =>
    Uint8List.fromList([
      ...zip.sublist(0, zip.length - 22),
      ...bytes,
      ...zip.sublist(zip.length - 22),
    ]);

/// [zip] with the last [cut] bytes of its central directory removed and the
/// end record kept as it was.
Uint8List _truncatedDirectory(Uint8List zip, int cut) => Uint8List.fromList([
  ...zip.sublist(0, zip.length - 22 - cut),
  ...zip.sublist(zip.length - 22),
]);

/// [zip] with the local CRC and sizes of every entry set to zero, as a
/// streaming writer using data descriptors leaves them.
Uint8List zeroLocalSizes(Uint8List zip) => _patch(zip, (d) {
  for (final r in centralRecordOffsets(zip)) {
    final local = d.getUint32(r + 42, Endian.little);
    for (final field in [14, 18, 22]) {
      d.setUint32(local + field, 0, Endian.little);
    }
  }
});

/// Two stored chapters whose bytes overlap: the first one's data holds the
/// second one's local header and data (the overlapping-file zip bomb).
Uint8List overlappingEpub() {
  final data = utf8.encode('<html><body>shared</body></html>');
  const second = 'OEBPS/b.xhtml';
  final crc = zipCrc32Update(0, data);
  final inner = [..._local(second, crc, data.length), ...data];
  final outerCrc = zipCrc32Update(0, inner);
  const first = 'OEBPS/a.xhtml';
  final body = [..._local(first, outerCrc, inner.length), ...inner];
  final cd = [
    ..._central(first, outerCrc, inner.length, 0),
    ..._central(second, crc, data.length, 30 + first.length),
  ];
  return Uint8List.fromList([
    ...body,
    ...cd,
    ..._u32(0x06054b50),
    ..._u16(0),
    ..._u16(0),
    ..._u16(2),
    ..._u16(2),
    ..._u32(cd.length),
    ..._u32(body.length),
    ..._u16(0),
  ]);
}

List<int> _local(String name, int crc, int size) => [
  ..._u32(0x04034b50),
  ..._u16(20),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0x21),
  ..._u32(crc),
  ..._u32(size),
  ..._u32(size),
  ..._u16(name.length),
  ..._u16(0),
  ...name.codeUnits,
];

List<int> _central(String name, int crc, int size, int offset) => [
  ..._u32(0x02014b50),
  ..._u16(20),
  ..._u16(20),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0x21),
  ..._u32(crc),
  ..._u32(size),
  ..._u32(size),
  ..._u16(name.length),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u16(0),
  ..._u32(0),
  ..._u32(offset),
  ...name.codeUnits,
];

List<int> _u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
List<int> _u32(int v) => [
  v & 0xFF,
  (v >> 8) & 0xFF,
  (v >> 16) & 0xFF,
  (v >> 24) & 0xFF,
];

ZipFixtureEntry _unixEntry(String name, int type) => ZipFixtureEntry(
  name,
  const [],
  method: 0,
  versionMadeBy: 0x031E,
  externalAttributes: (type | 0x1A4) << 16,
);

/// Every hostile archive of the corpus with the problem it must raise.
List<HostileEpub> hostileEpubCorpus() {
  HostileEpub name(String label, Object entryName) => HostileEpub(
    'unsafe name: $label',
    epubWithEntryNamed(entryName),
    EpubArchiveProblem.unsafeName,
  );
  final valid = minimalEpub();
  return [
    // Names.
    name('parent traversal', '../../x.xhtml'),
    name('traversal after a folder', 'OEBPS/../../x.xhtml'),
    name('a bare parent segment', '..'),
    name('a trailing parent segment', 'OEBPS/..'),
    name('absolute path', '/etc/x.xhtml'),
    name('drive letter with slash', 'C:/x.xhtml'),
    name('drive-relative name', 'C:x.xhtml'),
    name('backslash traversal', r'..\..\x.xhtml'),
    name('backslash separators', r'OEBPS\x.xhtml'),
    name('UNC path', r'\\server\share\x.xhtml'),
    name('current-folder segment', 'OEBPS/./x.xhtml'),
    name('empty segment', 'OEBPS//x.xhtml'),
    name('NUL byte', 'OEBPS/x.xhtml\u0000.png'),
    name('control character', 'OEBPS/x\u0007.xhtml'),
    name('DEL and C1 controls', 'OEBPS/x\u0085.xhtml'),
    name('right-to-left override', 'OEBPS/\u202Elmthx.exe'),
    name('bidi isolate', 'OEBPS/\u2067x.xhtml'),
    name('zero-width space', 'OEBPS/ch\u200Bapter1.xhtml'),
    name('byte-order mark', '\uFEFFOEBPS/x.xhtml'),
    name('no-break space', 'OEBPS/a\u00A0b.xhtml'),
    name('trailing dot', 'OEBPS/x.xhtml.'),
    name('trailing space', 'OEBPS/x.xhtml '),
    name('decomposed accent (NFD)', 'OEBPS/cafe\u0301.xhtml'),
    name('conjoining Hangul jamo', 'OEBPS/\u1100\u1161.xhtml'),
    name('ohm sign singleton', 'OEBPS/\u2126.xhtml'),
    name('segment over 255 bytes', 'OEBPS/${'a' * 250}.xhtml'),
    name('name over 1024 characters', List.filled(5, 'a' * 250).join('/')),
    name('nested too deep', '${List.filled(12, 'd').join('/')}/x.xhtml'),
    name('undecodable bytes', [0x4F, 0x2F, 0xFF, 0xFE, 0x2E, 0x78]),
    name('unsafe name on a skipped entry', 'OEBPS/../evil.js'),
    // Links and special files.
    HostileEpub(
      'symbolic link',
      minimalEpub([
        ZipFixtureEntry.symlink('OEBPS/link.xhtml', '../../../etc/passwd'),
      ]),
      EpubArchiveProblem.specialEntry,
    ),
    HostileEpub(
      'character device',
      minimalEpub([_unixEntry('OEBPS/dev.xhtml', 0x2000)]),
      EpubArchiveProblem.specialEntry,
    ),
    HostileEpub(
      'block device',
      minimalEpub([_unixEntry('OEBPS/blk.xhtml', 0x6000)]),
      EpubArchiveProblem.specialEntry,
    ),
    HostileEpub(
      'FIFO',
      minimalEpub([_unixEntry('OEBPS/fifo.xhtml', 0x1000)]),
      EpubArchiveProblem.specialEntry,
    ),
    HostileEpub(
      'socket',
      minimalEpub([_unixEntry('OEBPS/sock.xhtml', 0xC000)]),
      EpubArchiveProblem.specialEntry,
    ),
    HostileEpub(
      'folder entry holding data',
      minimalEpub([
        ZipFixtureEntry('OEBPS/data/', utf8.encode('hidden'), method: 0),
      ]),
      EpubArchiveProblem.specialEntry,
    ),
    // Nested archives.
    HostileEpub(
      'nested zip',
      minimalEpub([ZipFixtureEntry('OEBPS/inner.zip', valid)]),
      EpubArchiveProblem.nestedArchive,
    ),
    HostileEpub(
      'nested EPUB',
      minimalEpub([ZipFixtureEntry('OEBPS/other.EPUB', valid)]),
      EpubArchiveProblem.nestedArchive,
    ),
    HostileEpub(
      'nested tarball',
      minimalEpub([
        ZipFixtureEntry('extras/x.tar.gz', const [1, 2, 3]),
      ]),
      EpubArchiveProblem.nestedArchive,
    ),
    HostileEpub(
      'zip disguised as an image',
      minimalEpub([ZipFixtureEntry('OEBPS/images/cover.png', valid)]),
      EpubArchiveProblem.nestedArchive,
    ),
    HostileEpub(
      'gzip disguised as a chapter',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/chapter2.xhtml',
          gzip.encode(utf8.encode('<html/>')),
        ),
      ]),
      EpubArchiveProblem.nestedArchive,
    ),
    // Collisions.
    HostileEpub(
      'duplicate name',
      epubWithEntryNamed('OEBPS/chapter1.xhtml'),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'case collision',
      epubWithEntryNamed('OEBPS/CHAPTER1.XHTML'),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'folder case collision',
      epubWithEntryNamed('oebps/chapter1.xhtml'),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'accent collision',
      epubWithEntryNamed('OEBPS/chäpter1.xhtml'),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'sharp s collision',
      minimalEpub([
        ZipFixtureEntry('OEBPS/strasse.xhtml', utf8.encode('<html/>')),
        ZipFixtureEntry('OEBPS/straße.xhtml', utf8.encode('<html/>')),
      ]),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'file used as a folder',
      epubWithEntryNamed('OEBPS/chapter1.xhtml/x.xhtml'),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'folder entry over a file',
      minimalEpub([ZipFixtureEntry.folder('OEBPS/style.css/')]),
      EpubArchiveProblem.duplicateName,
    ),
    HostileEpub(
      'duplicate of a skipped entry',
      minimalEpub([
        ZipFixtureEntry('scripts/a.js', utf8.encode('x')),
        ZipFixtureEntry('scripts/A.js', utf8.encode('y')),
      ]),
      EpubArchiveProblem.duplicateName,
    ),
    // Limits.
    HostileEpub(
      '10,001 entries',
      buildZip([
        for (var i = 0; i < 10001; i++)
          ZipFixtureEntry('OEBPS/f$i.xhtml', const [], method: 0),
      ]),
      EpubArchiveProblem.tooManyEntries,
    ),
    HostileEpub(
      'entry declaring more than 50 MB',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/huge.xhtml',
          utf8.encode('<html/>'),
          declaredSize: 50 * 1024 * 1024 + 1,
          declaredCompressedSize: 1024 * 1024,
        ),
      ]),
      EpubArchiveProblem.entryTooLarge,
    ),
    HostileEpub(
      'declared expansion over 400 MB',
      epubDeclaringExpansion(400),
      EpubArchiveProblem.expansionTooLarge,
    ),
    HostileEpub(
      'entry over the 200:1 ratio',
      epubWithHighRatioEntry(),
      EpubArchiveProblem.compressionRatio,
    ),
    HostileEpub(
      'archive over the 200:1 ratio in small entries',
      minimalEpub([
        for (var i = 0; i < 300; i++)
          ZipFixtureEntry('OEBPS/pad$i.css', Uint8List(60 * 1024)),
      ]),
      EpubArchiveProblem.compressionRatio,
    ),
    HostileEpub(
      'lying uncompressed size',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/liar.xhtml',
          Uint8List.fromList(List.filled(3 * 1024 * 1024, 0x61)),
          declaredSize: 100 * 1024,
        ),
      ]),
      EpubArchiveProblem.largerThanDeclared,
    ),
    HostileEpub(
      'entry shorter than it declares',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/short.xhtml',
          utf8.encode('<html>short</html>'),
          declaredSize: 5000,
        ),
      ]),
      EpubArchiveProblem.checksumMismatch,
    ),
    HostileEpub(
      'overlapping entries',
      overlappingEpub(),
      EpubArchiveProblem.overlappingEntries,
    ),
    HostileEpub(
      'data before the first entry',
      _withPrefix(valid, List.filled(64, 0x20)),
      EpubArchiveProblem.overlappingEntries,
    ),
    // Container features.
    HostileEpub(
      'encrypted entry',
      minimalEpub([
        ZipFixtureEntry('OEBPS/secret.xhtml', utf8.encode('x'), flags: 0x01),
      ]),
      EpubArchiveProblem.encrypted,
    ),
    HostileEpub(
      'AES-encrypted entry',
      minimalEpub([
        ZipFixtureEntry('OEBPS/aes.xhtml', utf8.encode('x'), method: 99),
      ]),
      EpubArchiveProblem.encrypted,
    ),
    HostileEpub(
      'unsupported compression method',
      minimalEpub([
        ZipFixtureEntry('OEBPS/bz.xhtml', utf8.encode('x'), method: 12),
      ]),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'stored entry with differing sizes',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/odd.xhtml',
          utf8.encode('x'),
          method: 0,
          declaredCompressedSize: 9,
        ),
      ]),
      EpubArchiveProblem.corrupt,
    ),
    HostileEpub(
      'CRC mismatch',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/bad.xhtml',
          utf8.encode('<html><body>${'x' * 64}</body></html>'),
          method: 0,
          corruptData: true,
        ),
      ]),
      EpubArchiveProblem.checksumMismatch,
    ),
    HostileEpub(
      'local name differs from the directory',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/one.xhtml',
          utf8.encode('x'),
          localName: 'OEBPS/two.xhtml',
        ),
      ]),
      EpubArchiveProblem.corrupt,
    ),
    HostileEpub(
      'local size differs from the directory',
      _patch(valid, (d) => d.setUint32(22, 19, Endian.little)),
      EpubArchiveProblem.corrupt,
    ),
    HostileEpub(
      'truncated central directory',
      _truncatedDirectory(valid, 10),
      EpubArchiveProblem.corrupt,
    ),
    HostileEpub(
      'truncated archive',
      Uint8List.sublistView(valid, 0, valid.length ~/ 2),
      EpubArchiveProblem.corrupt,
    ),
    HostileEpub(
      'zip64 marker in the end record',
      _patch(valid, (d) {
        d.setUint16(valid.length - 22 + 8, 0xFFFF, Endian.little);
        d.setUint16(valid.length - 22 + 10, 0xFFFF, Endian.little);
      }),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'zip64 marker in an entry',
      minimalEpub([
        ZipFixtureEntry(
          'OEBPS/z64.xhtml',
          utf8.encode('x'),
          declaredSize: 0xFFFFFFFF,
        ),
      ]),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'zip64 marker in a local header',
      _patch(valid, (d) {
        d.setUint32(18, 0xFFFFFFFF, Endian.little);
        d.setUint32(22, 0xFFFFFFFF, Endian.little);
      }),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'zip64 locator before the end record',
      _beforeEndRecord(valid, [
        ..._u32(0x07064b50),
        ..._u32(0),
        ..._u32(0),
        ..._u32(0),
        ..._u32(1),
      ]),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'split archive',
      _patch(
        valid,
        (d) => d.setUint16(valid.length - 22 + 4, 1, Endian.little),
      ),
      EpubArchiveProblem.unsupported,
    ),
    HostileEpub(
      'only folders',
      buildZip([ZipFixtureEntry.folder('OEBPS/')]),
      EpubArchiveProblem.corrupt,
    ),
  ];
}

/// An [ImportFileSystem] over a [MemoryImportFileSystem] that records every
/// path it is asked to create, write, rename or delete.
final class RecordingImportFileSystem implements ImportFileSystem {
  RecordingImportFileSystem(this.inner);

  final MemoryImportFileSystem inner;

  /// Every path changed, in call order (both paths of a rename).
  final List<String> changedPaths = [];

  @override
  Future<ImportEntryInfo?> stat(String path) => inner.stat(path);

  @override
  Future<ChunkReader> openRead(String path) => inner.openRead(path);

  @override
  Future<ChunkWriter> createWrite(String path) {
    changedPaths.add(path);
    return inner.createWrite(path);
  }

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) {
    changedPaths.add(path);
    return inner.createDirectory(path, recursive: recursive);
  }

  @override
  Future<void> rename(String from, String to) {
    changedPaths
      ..add(from)
      ..add(to);
    return inner.rename(from, to);
  }

  @override
  Future<void> delete(String path) {
    changedPaths.add(path);
    return inner.delete(path);
  }

  @override
  Future<List<String>> list(String path) => inner.list(path);

  @override
  Future<String> resolveLinks(String path) => inner.resolveLinks(path);
}
