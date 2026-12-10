/// Strict reader for `.golpo` plugin package archives (task 1.7 of
/// add-plugin-runtime; design D9, threat T16).
///
/// A package is a zip archive holding exactly `manifest.json`, the JavaScript
/// bundle the manifest names, an optional icon (PNG or SVG) the manifest names
/// and an optional detached `signature` (plugin-package spec, "Package
/// layout"). The reader parses the zip container itself (no archive library:
/// every rule below is enforced here, before and while bytes are written) and
/// stages the entries into a fresh, unpredictably named directory under an
/// injected base directory. On any failure it throws a [PackageException] and
/// removes the staging directory, so nothing is left behind.
///
/// The container must be a plain, single-disk zip in one canonical layout:
///
/// * local headers and their data follow each other from offset 0 with no
///   gap, overlap or leading bytes, then the central directory, then one
///   end-of-central-directory record that ends the file (no archive comment,
///   no trailing bytes). Every byte of the archive is accounted for, which
///   also rules out a second end record, prepended stubs and hidden entries;
/// * every central directory field (name bytes, method, flags, CRC, sizes,
///   version needed) equals its local header copy;
/// * methods: stored (0) and deflate (8) only. Encrypted entries (flag bits 0,
///   6 and 13, or the AES extra field), data descriptors (flag bit 3), zip64
///   (extra field 0x0001, saturated sizes, offsets or counts) and any other
///   flag bit are refused. Data descriptors are refused although many tools
///   can emit them: the design leaves them open and with them the sizes in
///   the headers are not authoritative, so the stricter choice is made here;
///   the SDK pack tool (add-reference-plugins) writes plain headers;
/// * version needed to extract at most 2.0, no entry comments.
///
/// Entry rules, in the order they are checked (first failure wins):
///
/// 1. `package.unsafe-path`: empty or over-long names, absolute paths, `.` or
///    `..` segments, empty segments, backslashes, `:` (drive letters, NTFS
///    streams), control, bidirectional-override or zero-width characters,
///    names that are not valid UTF-8 when flagged as UTF-8 or not ASCII when
///    not flagged (their meaning differs between readers), symbolic links and
///    other special files (Unix mode in the external attributes, DOS volume
///    labels), duplicate names and names equal ignoring case. Every name that
///    can be staged is ASCII from `[A-Za-z0-9._-]`, so Unicode normalisation
///    collisions cannot reach staging; non-ASCII names fail the allowlist.
/// 2. `package.unexpected-entry`: directories (trailing `/` or directory
///    attributes), names outside the allowlist, more than
///    [maxArchiveEntries] entries, nested archives or native binaries inside
///    an entry (detected by magic bytes) and icons that are not PNG or SVG.
/// 3. Size: total declared size over [maxPackageBytes], manifest over 256 KB,
///    icon over [maxIconBytes] or signature over [maxSignatureBytes] give
///    `package.too-large` before anything is extracted.
/// 4. The manifest is read strictly (`decodeStrictJson`); its `bundle.file`
///    must be a single file name ending in `.js`
///    (`package.bundle-path-invalid`) present in the archive
///    (`package.bundle-missing`), and its optional `icon.file` a single file
///    name ending in `.png` or `.svg` present in the archive
///    (`manifest.invalid-field`). Full manifest validation runs after
///    staging, on the staged bytes.
///
/// Extraction streams each entry through a CRC-32, a SHA-256 and a byte
/// counter, in chunks. A chunk is written only if the entry stays within its
/// declared size and the package within [maxPackageBytes]; otherwise the
/// reader stops with `package.too-large` without writing it. A decompression
/// bomb is therefore stopped after at most one inflated chunk (64 KB) past the
/// declared size has been held in memory, and the bytes written to disk never
/// exceed the declared sizes, which are themselves within the budget,
/// whatever the headers claim. Data shorter than declared, a CRC mismatch or
/// a corrupt deflate stream give `package.unreadable`.
///
/// File modes, timestamps and other attributes from the archive are never
/// applied: staged files are created by the reader with default permissions.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'crc32.dart';

/// A rejected package: one or more [PackageError]s, the first being the one
/// that stopped the read.
class PackageException implements Exception {
  PackageException(List<PackageError> errors)
    : assert(errors.isNotEmpty),
      errors = List.unmodifiable(errors);

  PackageException.single(PackageError error) : this([error]);

  /// Every reason the package was rejected (a manifest can have several).
  final List<PackageError> errors;

  /// The reason that stopped the read.
  PackageError get error => errors.first;

  @override
  String toString() => 'PackageException(${errors.join(', ')})';
}

/// What a staged file is in the package layout.
enum StagedRole { manifest, bundle, icon, signature }

/// One file written to the staging directory.
class StagedFile {
  const StagedFile({
    required this.role,
    required this.name,
    required this.path,
    required this.size,
    required this.sha256,
  });

  final StagedRole role;

  /// The entry name, which is also the file name inside the staging
  /// directory.
  final String name;

  /// Absolute path of the staged file.
  final String path;

  /// Size in bytes.
  final int size;

  /// Lowercase hex SHA-256 of the file, computed while it was written.
  final String sha256;

  @override
  String toString() => 'StagedFile($name, $size bytes, sha256 $sha256)';
}

/// A package whose archive passed the layout checks, staged on disk.
class StagedPackage {
  StagedPackage({
    required this.directory,
    required List<StagedFile> files,
    required this.manifestBytes,
  }) : files = List.unmodifiable(files);

  /// The staging directory holding exactly [files] and nothing else.
  final Directory directory;

  /// The staged files, in the order manifest, bundle, icon, signature.
  final List<StagedFile> files;

  /// The bytes of `manifest.json`, as staged.
  final Uint8List manifestBytes;

  StagedFile get manifest => _role(StagedRole.manifest)!;

  StagedFile get bundle => _role(StagedRole.bundle)!;

  StagedFile? get icon => _role(StagedRole.icon);

  StagedFile? get signature => _role(StagedRole.signature);

  StagedFile? _role(StagedRole role) {
    for (final f in files) {
      if (f.role == role) return f;
    }
    return null;
  }

  /// Deletes the staging directory (after a failed later check, or once the
  /// installer has committed the files elsewhere).
  Future<void> discard() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}

/// Called after every write to a staged file with the entry name and the
/// number of bytes written (for audit logging and tests).
typedef StagingWriteObserver = void Function(String entryName, int bytes);

/// Name of the manifest entry.
const manifestEntryName = 'manifest.json';

/// Name of the detached signature entry.
const signatureEntryName = 'signature';

/// Reads `.golpo` archives into staging directories under [stagingBase].
class ArchiveReader {
  ArchiveReader({required this.stagingBase, this.onWrite});

  /// Directory in which each read creates its own fresh staging directory.
  /// It must exist; it is never written to directly.
  final Directory stagingBase;

  /// Optional observer of every staged write.
  final StagingWriteObserver? onWrite;

  /// Reads an archive held in memory. The bytes are copied first, so a caller
  /// changing its buffer during the read cannot alter what was checked.
  Future<StagedPackage> readBytes(List<int> archive) async {
    if (archive.length > maxArchiveBytes) {
      throw PackageException.single(_tooLargeArchive(archive.length));
    }
    return _read(Uint8List.fromList(archive));
  }

  /// Reads an archive from a byte stream (a download body, a picked file),
  /// refusing it as soon as more than [maxArchiveBytes] arrive. The stream is
  /// cancelled at that point.
  Future<StagedPackage> readStream(Stream<List<int>> archive) async {
    final builder = BytesBuilder(copy: true);
    await for (final chunk in archive) {
      if (builder.length + chunk.length > maxArchiveBytes) {
        throw PackageException.single(
          _tooLargeArchive(builder.length + chunk.length),
        );
      }
      builder.add(chunk);
    }
    return _read(builder.takeBytes());
  }

  /// Reads an archive file, checking its length before reading it.
  Future<StagedPackage> readFile(File file) async {
    final handle = await file.open();
    final Uint8List bytes;
    try {
      final length = await handle.length();
      if (length > maxArchiveBytes) {
        throw PackageException.single(_tooLargeArchive(length));
      }
      bytes = await handle.read(length);
      if (bytes.length != length) {
        throw PackageException.single(
          _unreadable('the file changed while it was read'),
        );
      }
    } finally {
      await handle.close();
    }
    return _read(bytes);
  }

  Future<StagedPackage> _read(Uint8List archive) async {
    final plan = _plan(archive);
    final staging = await stagingBase.createTemp('golpo-staging-');
    try {
      return await _extract(archive, plan, staging);
    } catch (_) {
      await _removeQuietly(staging);
      rethrow;
    }
  }

  // ---------------------------------------------------------------- planning

  /// Every check that needs no extraction except the manifest's, which is
  /// inflated in memory (it is at most 256 KB).
  _Plan _plan(Uint8List archive) {
    final entries = _ZipParser(archive).parse();

    // Allowlist, first pass: anything that cannot be the manifest, the
    // signature or a flat file name (bundle, icon) is refused before any
    // byte is inflated.
    for (final e in entries) {
      if (e.name != manifestEntryName &&
          e.name != signatureEntryName &&
          !_isFlatFileName(e.name)) {
        throw PackageException.single(
          _unexpected(e.name, 'not a file the package layout allows'),
        );
      }
    }

    var total = 0;
    for (final e in entries) {
      total += e.uncompressedSize;
    }
    if (total > maxPackageBytes) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.packageTooLarge,
          detail:
              'entries declare $total bytes uncompressed, limit is '
              '$maxPackageBytes',
        ),
      );
    }

    final byName = {for (final e in entries) e.name: e};
    final manifestEntry = byName[manifestEntryName];
    if (manifestEntry == null) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.packageUnreadable,
          field: manifestEntryName,
          detail: 'the archive has no manifest.json',
        ),
      );
    }
    _checkDeclaredSize(manifestEntry, maxManifestBytes);
    final manifestBytes = _inflateToMemory(archive, manifestEntry);
    _checkContent(manifestEntry.name, manifestBytes, StagedRole.manifest);
    final names = _manifestFileNames(manifestBytes);

    // Allowlist, final pass, now that the manifest names the bundle and icon.
    final allowed = <String, StagedRole>{
      manifestEntryName: StagedRole.manifest,
      signatureEntryName: StagedRole.signature,
      names.bundle: StagedRole.bundle,
      if (names.icon != null) names.icon!: StagedRole.icon,
    };
    for (final e in entries) {
      if (!allowed.containsKey(e.name)) {
        throw PackageException.single(
          _unexpected(e.name, 'not named by the manifest'),
        );
      }
    }
    final bundle = byName[names.bundle];
    if (bundle == null) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.packageBundleMissing,
          field: names.bundle,
          detail: 'the bundle named by the manifest is not in the archive',
        ),
      );
    }
    final icon = names.icon == null ? null : byName[names.icon];
    if (names.icon != null && icon == null) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.manifestInvalidField,
          field: 'icon.file',
          value: names.icon,
          detail: 'the icon named by the manifest is not in the archive',
        ),
      );
    }
    if (icon != null) _checkDeclaredSize(icon, maxIconBytes);
    final signature = byName[signatureEntryName];
    if (signature != null) _checkDeclaredSize(signature, maxSignatureBytes);

    return _Plan(
      manifest: manifestEntry,
      manifestBytes: manifestBytes,
      ordered: [
        (StagedRole.bundle, bundle),
        if (icon != null) (StagedRole.icon, icon),
        if (signature != null) (StagedRole.signature, signature),
      ],
    );
  }

  void _checkDeclaredSize(_Entry e, int limit) {
    if (e.uncompressedSize > limit) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.packageTooLarge,
          field: e.name,
          detail:
              '${e.name} declares ${e.uncompressedSize} bytes, limit is '
              '$limit',
        ),
      );
    }
  }

  /// The bundle and icon names from the manifest, read strictly.
  ({String bundle, String? icon}) _manifestFileNames(Uint8List bytes) {
    final Object? json;
    try {
      json = decodeStrictJson(bytes);
    } on StrictJsonException catch (e) {
      throw PackageException.single(e.error);
    }
    if (json is! Map<String, Object?>) {
      throw PackageException.single(
        const PackageError(
          PackageErrorCode.manifestMalformed,
          detail: 'top level is not an object',
        ),
      );
    }
    final bundle = _fileField(json, 'bundle', required: true)!;
    if (!_isFlatFileName(bundle) ||
        !bundle.endsWith('.js') ||
        _isReservedName(bundle)) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.packageBundlePathInvalid,
          field: 'bundle.file',
          value: bundle,
          detail:
              'the bundle must be a single file name ending in .js beside '
              'the manifest',
        ),
      );
    }
    final icon = _fileField(json, 'icon', required: false);
    if (icon != null &&
        (!_isFlatFileName(icon) ||
            !(icon.endsWith('.png') || icon.endsWith('.svg')) ||
            _isReservedName(icon) ||
            icon.toLowerCase() == bundle.toLowerCase())) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.manifestInvalidField,
          field: 'icon.file',
          value: icon,
          detail:
              'the icon must be a single file name ending in .png or .svg, '
              'different from the bundle',
        ),
      );
    }
    return (bundle: bundle, icon: icon);
  }

  String? _fileField(
    Map<String, Object?> json,
    String section, {
    required bool required,
  }) {
    if (!json.containsKey(section)) {
      if (!required) return null;
      throw PackageException.single(
        PackageError(PackageErrorCode.manifestMissingField, field: section),
      );
    }
    final map = json[section];
    if (map is! Map<String, Object?>) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.manifestInvalidField,
          field: section,
          detail: 'expected an object',
        ),
      );
    }
    final field = '$section.file';
    if (!map.containsKey('file')) {
      throw PackageException.single(
        PackageError(PackageErrorCode.manifestMissingField, field: field),
      );
    }
    final file = map['file'];
    if (file is! String) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.manifestInvalidField,
          field: field,
          detail: 'expected a string',
        ),
      );
    }
    return file;
  }

  /// Inflates [e] into memory (used for the manifest only, at most 256 KB).
  Uint8List _inflateToMemory(Uint8List archive, _Entry e) {
    final out = BytesBuilder(copy: true);
    final crc = Crc32();
    for (final chunk in _EntryInflater(archive, e).chunks()) {
      if (out.length + chunk.length > e.uncompressedSize) {
        throw PackageException.single(_inflatesPastDeclared(e));
      }
      crc.add(chunk);
      out.add(chunk);
    }
    _checkFinished(e, out.length, crc.value);
    return out.takeBytes();
  }

  // -------------------------------------------------------------- extraction

  Future<StagedPackage> _extract(
    Uint8List archive,
    _Plan plan,
    Directory staging,
  ) async {
    final stagingReal = await staging.resolveSymbolicLinks();
    final files = <StagedFile>[];
    var total = 0;

    // The manifest was inflated and checked while planning.
    final manifestFile = await _createStagedFile(
      stagingReal,
      plan.manifest.name,
    );
    final manifestSink = await manifestFile.open(mode: FileMode.writeOnly);
    try {
      await manifestSink.writeFrom(plan.manifestBytes);
      onWrite?.call(plan.manifest.name, plan.manifestBytes.length);
    } finally {
      await manifestSink.close();
    }
    total += plan.manifestBytes.length;
    files.add(
      StagedFile(
        role: StagedRole.manifest,
        name: plan.manifest.name,
        path: manifestFile.path,
        size: plan.manifestBytes.length,
        sha256: _hex(const DartSha256().hashSync(plan.manifestBytes).bytes),
      ),
    );

    for (final (role, entry) in plan.ordered) {
      final file = await _createStagedFile(stagingReal, entry.name);
      final sink = await file.open(mode: FileMode.writeOnly);
      final crc = Crc32();
      final hash = const DartSha256().newHashSink();
      final head = BytesBuilder(copy: true);
      var written = 0;
      try {
        // Chunks are produced lazily, one at a time; each is checked against
        // the entry's declared size and the package budget before it is
        // hashed or written, so an over-budget chunk is never written.
        for (final chunk in _EntryInflater(archive, entry).chunks()) {
          if (written + chunk.length > entry.uncompressedSize) {
            throw PackageException.single(_inflatesPastDeclared(entry));
          }
          if (total + chunk.length > maxPackageBytes) {
            throw PackageException.single(
              PackageError(
                PackageErrorCode.packageTooLarge,
                field: entry.name,
                detail: 'package exceeds $maxPackageBytes bytes',
              ),
            );
          }
          written += chunk.length;
          total += chunk.length;
          crc.add(chunk);
          hash.add(chunk);
          if (head.length < archiveHeadBytes) {
            head.add(
              Uint8List.sublistView(
                chunk,
                0,
                math.min(chunk.length, archiveHeadBytes - head.length),
              ),
            );
          }
          await sink.writeFrom(chunk);
          onWrite?.call(entry.name, chunk.length);
        }
      } finally {
        await sink.close();
      }
      _checkFinished(entry, written, crc.value);
      _checkContent(entry.name, head.takeBytes(), role);
      hash.close();
      files.add(
        StagedFile(
          role: role,
          name: entry.name,
          path: file.path,
          size: written,
          sha256: _hex(hash.hashSync().bytes),
        ),
      );
    }

    // Final audit: the staging directory holds exactly the staged files.
    final listed = await Directory(stagingReal)
        .list(followLinks: false)
        .map((e) => e.path)
        .toList();
    final expected = {for (final f in files) f.path};
    if (listed.length != expected.length || !listed.every(expected.contains)) {
      throw StateError('staging directory content changed during extraction');
    }

    return StagedPackage(
      directory: Directory(stagingReal),
      files: files,
      manifestBytes: plan.manifestBytes,
    );
  }

  /// Creates `<staging>/<name>` exclusively and re-checks that it resolves to
  /// a regular file directly inside the staging directory.
  Future<File> _createStagedFile(String stagingReal, String name) async {
    // Names were checked to be flat, but check again at the point of use.
    if (!_isFlatFileName(name)) {
      throw PackageException.single(
        _unsafe(name, 'not a single file name at staging time'),
      );
    }
    final file = File('$stagingReal${Platform.pathSeparator}$name');
    await file.create(exclusive: true);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    final real = await file.resolveSymbolicLinks();
    if (type != FileSystemEntityType.file ||
        File(real).parent.path != stagingReal) {
      throw PackageException.single(
        _unsafe(name, 'staged file does not resolve inside staging'),
      );
    }
    return File(real);
  }

  void _checkFinished(_Entry e, int produced, int crc) {
    if (produced != e.uncompressedSize) {
      throw PackageException.single(
        _unreadable(
          '${e.name} holds $produced bytes but declares '
          '${e.uncompressedSize}',
          field: e.name,
        ),
      );
    }
    if (crc != e.crc32) {
      throw PackageException.single(
        _unreadable('${e.name} fails its CRC-32 check', field: e.name),
      );
    }
  }

  /// Content checks on the first bytes of an entry: no nested archives or
  /// native binaries anywhere, and icons must be PNG or SVG.
  void _checkContent(String name, Uint8List head, StagedRole role) {
    final kind = _embeddedFormat(head);
    if (kind != null) {
      throw PackageException.single(
        _unexpected(name, 'the entry is a $kind, which a package cannot hold'),
      );
    }
    if (role == StagedRole.icon) {
      final ok = name.endsWith('.png') ? _isPng(head) : _isSvgStart(head);
      if (!ok) {
        throw PackageException.single(
          _unexpected(name, 'the icon is not a PNG or SVG image'),
        );
      }
    }
  }
}

// ------------------------------------------------------------------ helpers

final _flatFileName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

bool _isFlatFileName(String name) =>
    name.length <= maxPackageFileNameLength && _flatFileName.hasMatch(name);

bool _isReservedName(String name) {
  final lower = name.toLowerCase();
  return lower == manifestEntryName || lower == signatureEntryName;
}

String _hex(List<int> bytes) {
  final b = StringBuffer();
  for (final byte in bytes) {
    b.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}

/// Renders a name for an error field: control and invisible characters are
/// escaped so a hostile name cannot forge log lines or UI text.
String _printable(String name) {
  final b = StringBuffer();
  for (final r in name.runes) {
    if (_isForbiddenRune(r)) {
      b.write('\\u{${r.toRadixString(16)}}');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

bool _isForbiddenRune(int r) =>
    r < 0x20 ||
    (r >= 0x7F && r <= 0x9F) ||
    (r >= 0x200B && r <= 0x200F) ||
    (r >= 0x202A && r <= 0x202E) ||
    (r >= 0x2066 && r <= 0x2069) ||
    r == 0xFEFF;

PackageError _unsafe(String name, String why) => PackageError(
  PackageErrorCode.packageUnsafePath,
  field: _printable(name),
  detail: why,
);

PackageError _unexpected(String name, String why) => PackageError(
  PackageErrorCode.packageUnexpectedEntry,
  field: _printable(name),
  detail: why,
);

PackageError _unreadable(String why, {String? field}) => PackageError(
  PackageErrorCode.packageUnreadable,
  field: field == null ? null : _printable(field),
  detail: why,
);

PackageError _tooLargeArchive(int length) => PackageError(
  PackageErrorCode.packageTooLarge,
  detail: 'archive is $length bytes, limit is $maxArchiveBytes',
);

PackageError _inflatesPastDeclared(_Entry e) => PackageError(
  PackageErrorCode.packageTooLarge,
  field: _printable(e.name),
  detail:
      '${e.name} expands past its declared ${e.uncompressedSize} bytes; '
      'extraction stopped',
);

Future<void> _removeQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } on FileSystemException {
    // Nothing more can be done; the caller still gets the original error.
  }
}

bool _startsWith(Uint8List head, List<int> magic, [int at = 0]) {
  if (head.length < at + magic.length) return false;
  for (var i = 0; i < magic.length; i++) {
    if (head[at + i] != magic[i]) return false;
  }
  return true;
}

const _pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

bool _isPng(Uint8List head) => _startsWith(head, _pngMagic);

bool _isSvgStart(Uint8List head) {
  var i = _startsWith(head, const [0xEF, 0xBB, 0xBF]) ? 3 : 0;
  while (i < head.length &&
      (head[i] == 0x20 ||
          head[i] == 0x09 ||
          head[i] == 0x0A ||
          head[i] == 0x0D)) {
    i++;
  }
  return i < head.length && head[i] == 0x3C; // '<'
}

/// Archive, compressed-stream and native-binary signatures that must never
/// appear at the start of a package entry.
const _forbiddenMagic = <(String, List<int>, int)>[
  ('zip archive', [0x50, 0x4B, 0x03, 0x04], 0),
  ('zip archive', [0x50, 0x4B, 0x05, 0x06], 0),
  ('zip archive', [0x50, 0x4B, 0x07, 0x08], 0),
  ('gzip stream', [0x1F, 0x8B], 0),
  ('bzip2 stream', [0x42, 0x5A, 0x68], 0),
  ('xz stream', [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00], 0),
  ('7z archive', [0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C], 0),
  ('rar archive', [0x52, 0x61, 0x72, 0x21, 0x1A, 0x07], 0),
  ('zstd stream', [0x28, 0xB5, 0x2F, 0xFD], 0),
  ('lz4 stream', [0x04, 0x22, 0x4D, 0x18], 0),
  ('cab archive', [0x4D, 0x53, 0x43, 0x46], 0),
  ('ar archive', [0x21, 0x3C, 0x61, 0x72, 0x63, 0x68, 0x3E, 0x0A], 0),
  // not-a-limit: offset of the ustar magic in a tar header (POSIX)
  ('tar archive', [0x75, 0x73, 0x74, 0x61, 0x72], 257),
  ('ELF binary', [0x7F, 0x45, 0x4C, 0x46], 0),
  ('Mach-O binary', [0xFE, 0xED, 0xFA, 0xCE], 0),
  ('Mach-O binary', [0xFE, 0xED, 0xFA, 0xCF], 0),
  ('Mach-O binary', [0xCE, 0xFA, 0xED, 0xFE], 0),
  ('Mach-O binary', [0xCF, 0xFA, 0xED, 0xFE], 0),
  ('Mach-O universal binary', [0xCA, 0xFE, 0xBA, 0xBE], 0),
  ('WebAssembly module', [0x00, 0x61, 0x73, 0x6D], 0),
  ('Dalvik executable', [0x64, 0x65, 0x78, 0x0A], 0),
];

String? _embeddedFormat(Uint8List head) {
  for (final (kind, magic, at) in _forbiddenMagic) {
    if (_startsWith(head, magic, at)) return kind;
  }
  return null;
}

// --------------------------------------------------------------- zip model

class _Entry {
  _Entry({
    required this.name,
    required this.nameBytes,
    required this.versionNeeded,
    required this.flags,
    required this.method,
    required this.crc32,
    required this.compressedSize,
    required this.uncompressedSize,
    required this.localOffset,
  });

  final String name;
  final Uint8List nameBytes;
  final int versionNeeded;
  final int flags;
  final int method;
  final int crc32;
  final int compressedSize;
  final int uncompressedSize;
  final int localOffset;

  /// Offset of the entry's data, set once its local header is checked.
  late final int dataOffset;
}

class _Plan {
  _Plan({
    required this.manifest,
    required this.manifestBytes,
    required this.ordered,
  });

  final _Entry manifest;
  final Uint8List manifestBytes;
  final List<(StagedRole, _Entry)> ordered;
}

const _sigLocal = 0x04034b50;
const _sigCentral = 0x02014b50;
const _sigEnd = 0x06054b50;
const _sigZip64Locator = 0x07064b50;
const _eocdSize = 22;
const _centralSize = 46;
const _localSize = 30;
const _methodStored = 0;
const _methodDeflate = 8;
const _flagEncrypted = 0x0001;
const _flagDataDescriptor = 0x0008;
const _flagStrongEncryption = 0x0040;
const _flagUtf8 = 0x0800;
const _flagMaskedHeaders = 0x2000;

/// Flags an entry may carry: deflate options (bits 1, 2) and UTF-8 names.
const _allowedFlags = 0x0006 | _flagUtf8;
const _maxVersionNeeded = 20;
const _extraZip64 = 0x0001;
const _extraAes = 0x9901;

/// Parses and cross-checks the zip structure; no inflation.
class _ZipParser {
  _ZipParser(this.bytes)
    : data = ByteData.sublistView(bytes),
      length = bytes.length;

  final Uint8List bytes;
  final ByteData data;
  final int length;

  int _u16(int at) => data.getUint16(at, Endian.little);

  int _u32(int at) => data.getUint32(at, Endian.little);

  Never _fail(String why) => throw PackageException.single(_unreadable(why));

  List<_Entry> parse() {
    if (length < _eocdSize) _fail('too short to be a zip archive');
    final eocd = length - _eocdSize;
    if (_u32(eocd) != _sigEnd) {
      _fail(
        'no end-of-central-directory record at the end of the file '
        '(truncated, trailing bytes or an archive comment)',
      );
    }
    final disk = _u16(eocd + 4);
    final cdDisk = _u16(eocd + 6);
    final onDisk = _u16(eocd + 8);
    final count = _u16(eocd + 10);
    final cdSize = _u32(eocd + 12);
    final cdOffset = _u32(eocd + 16);
    final commentLength = _u16(eocd + 20);
    if (commentLength != 0) _fail('archive comments are not allowed');
    if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
      _fail('zip64 archives are not supported');
    }
    if (length >= _eocdSize + 20 && _u32(eocd - 20) == _sigZip64Locator) {
      _fail('zip64 archives are not supported');
    }
    if (disk != 0 || cdDisk != 0 || onDisk != count) {
      _fail('multi-disk archives are not supported');
    }
    if (count == 0) _fail('the archive is empty');
    if (count > maxArchiveEntries) {
      throw PackageException.single(
        PackageError(
          PackageErrorCode.packageUnexpectedEntry,
          detail: 'the archive lists $count entries; a package has at most 4',
        ),
      );
    }
    if (cdOffset + cdSize != eocd) {
      _fail('the central directory does not end where the end record starts');
    }

    final entries = _central(cdOffset, eocd, count);
    _checkNames(entries);
    _locals(entries, cdOffset);
    return entries;
  }

  List<_Entry> _central(int start, int end, int count) {
    final entries = <_Entry>[];
    var at = start;
    for (var i = 0; i < count; i++) {
      if (at + _centralSize > end) _fail('central directory is truncated');
      if (_u32(at) != _sigCentral) _fail('bad central directory record');
      final versionNeeded = _u16(at + 6);
      final flags = _u16(at + 8);
      final method = _u16(at + 10);
      final crc = _u32(at + 16);
      final csize = _u32(at + 20);
      final usize = _u32(at + 24);
      final nameLength = _u16(at + 28);
      final extraLength = _u16(at + 30);
      final commentLength = _u16(at + 32);
      final diskStart = _u16(at + 34);
      final external = _u32(at + 38);
      final localOffset = _u32(at + 42);
      final nameAt = at + _centralSize;
      final extraAt = nameAt + nameLength;
      final next = extraAt + extraLength + commentLength;
      if (next > end) _fail('central directory record overruns');
      final nameBytes = Uint8List.sublistView(bytes, nameAt, extraAt);

      final name = _decodeName(nameBytes, flags);
      _checkPath(name);
      _checkFlagsAndMethod(name, flags, method, versionNeeded);
      if (commentLength != 0) _fail('entry comments are not allowed');
      if (diskStart != 0) _fail('multi-disk archives are not supported');
      if (csize == 0xFFFFFFFF ||
          usize == 0xFFFFFFFF ||
          localOffset == 0xFFFFFFFF) {
        _fail('zip64 entries are not supported');
      }
      _checkExtra(extraAt, extraLength);
      if (method == _methodStored && csize != usize) {
        _fail('stored entry $name has different compressed and real sizes');
      }
      _checkAttributes(name, external);
      if (name.endsWith('/')) {
        throw PackageException.single(
          _unexpected(name, 'directory entries are not allowed'),
        );
      }
      entries.add(
        _Entry(
          name: name,
          nameBytes: nameBytes,
          versionNeeded: versionNeeded,
          flags: flags,
          method: method,
          crc32: crc,
          compressedSize: csize,
          uncompressedSize: usize,
          localOffset: localOffset,
        ),
      );
      at = next;
    }
    if (at != end) _fail('unaccounted bytes in the central directory');
    return entries;
  }

  String _decodeName(Uint8List nameBytes, int flags) {
    if (nameBytes.isEmpty) {
      throw PackageException.single(_unsafe('', 'empty entry name'));
    }
    if (nameBytes.length > maxEntryNameBytes) {
      throw PackageException.single(
        _unsafe(
          latin1.decode(nameBytes.sublist(0, archiveDiagnosticNameBytes)),
          'entry name longer than $maxEntryNameBytes bytes',
        ),
      );
    }
    if ((flags & _flagUtf8) != 0) {
      try {
        return const Utf8Decoder(allowMalformed: false).convert(nameBytes);
      } on FormatException {
        throw PackageException.single(
          _unsafe(latin1.decode(nameBytes), 'entry name is not valid UTF-8'),
        );
      }
    }
    if (nameBytes.any((b) => b >= 0x80)) {
      // Without the UTF-8 flag the name is CP437 to some readers and UTF-8
      // to others; refuse the ambiguity.
      throw PackageException.single(
        _unsafe(
          latin1.decode(nameBytes),
          'non-ASCII entry name without the UTF-8 flag',
        ),
      );
    }
    return ascii.decode(nameBytes);
  }

  void _checkPath(String name) {
    for (final r in name.runes) {
      if (_isForbiddenRune(r)) {
        throw PackageException.single(
          _unsafe(name, 'control or invisible character in the name'),
        );
      }
    }
    if (name.startsWith('/')) {
      throw PackageException.single(_unsafe(name, 'absolute path'));
    }
    if (name.contains(r'\')) {
      throw PackageException.single(_unsafe(name, 'backslash in the name'));
    }
    if (name.contains(':')) {
      throw PackageException.single(
        _unsafe(name, 'drive letter or stream separator in the name'),
      );
    }
    final path = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
    for (final segment in path.split('/')) {
      if (segment.isEmpty) {
        throw PackageException.single(_unsafe(name, 'empty path segment'));
      }
      if (segment == '.' || segment == '..') {
        throw PackageException.single(
          _unsafe(name, 'relative path segment "$segment"'),
        );
      }
    }
  }

  void _checkFlagsAndMethod(
    String name,
    int flags,
    int method,
    int versionNeeded,
  ) {
    if ((flags &
            (_flagEncrypted | _flagStrongEncryption | _flagMaskedHeaders)) !=
        0) {
      _fail('$name is encrypted');
    }
    if ((flags & _flagDataDescriptor) != 0) {
      _fail('$name uses a data descriptor, which is not supported');
    }
    if ((flags & ~_allowedFlags) != 0) {
      _fail('$name has unsupported flags 0x${flags.toRadixString(16)}');
    }
    if (method != _methodStored && method != _methodDeflate) {
      _fail('$name uses unsupported compression method $method');
    }
    if (versionNeeded > _maxVersionNeeded) {
      _fail('$name needs zip version $versionNeeded, which is not supported');
    }
  }

  void _checkExtra(int at, int extraLength) {
    final end = at + extraLength;
    var p = at;
    while (p < end) {
      if (p + 4 > end) _fail('malformed extra field');
      final id = _u16(p);
      final size = _u16(p + 2);
      if (p + 4 + size > end) _fail('malformed extra field');
      if (id == _extraZip64) _fail('zip64 entries are not supported');
      if (id == _extraAes) _fail('encrypted entries are not supported');
      p += 4 + size;
    }
  }

  /// Rejects links and special files from the host-specific attributes.
  /// The "version made by" host is not trusted to decide how attributes are
  /// read: both the Unix mode and the DOS bits are checked for every entry.
  void _checkAttributes(String name, int external) {
    final mode = external >>> 16;
    if (mode != 0) {
      final type = mode & 0xF000;
      if (type == 0xA000) {
        throw PackageException.single(_unsafe(name, 'symbolic link'));
      }
      if (type == 0x4000) {
        throw PackageException.single(
          _unexpected(name, 'directory entries are not allowed'),
        );
      }
      if (type != 0x8000 && type != 0) {
        throw PackageException.single(
          _unsafe(name, 'special file (mode 0${mode.toRadixString(8)})'),
        );
      }
    }
    final dos = external & 0xFF;
    if ((dos & 0x08) != 0) {
      throw PackageException.single(_unsafe(name, 'volume label entry'));
    }
    if ((dos & 0x10) != 0) {
      throw PackageException.single(
        _unexpected(name, 'directory entries are not allowed'),
      );
    }
  }

  void _checkNames(List<_Entry> entries) {
    final seen = <String>{};
    final folded = <String, String>{};
    for (final e in entries) {
      if (!seen.add(e.name)) {
        throw PackageException.single(_unsafe(e.name, 'duplicate entry name'));
      }
      final key = e.name.toLowerCase();
      final other = folded[key];
      if (other != null) {
        throw PackageException.single(
          _unsafe(e.name, 'differs only by case from "$other"'),
        );
      }
      folded[key] = e.name;
    }
  }

  /// Checks every local header against its central record and that local
  /// records tile the file from offset 0 up to the central directory.
  void _locals(List<_Entry> entries, int cdOffset) {
    final byOffset = [...entries]
      ..sort((a, b) => a.localOffset.compareTo(b.localOffset));
    var expected = 0;
    for (final e in byOffset) {
      if (e.localOffset != expected) {
        _fail(
          e.localOffset < expected
              ? 'entries overlap'
              : 'unaccounted bytes before ${e.name}',
        );
      }
      final at = e.localOffset;
      if (at + _localSize > cdOffset) {
        _fail('local header of ${e.name} overruns');
      }
      if (_u32(at) != _sigLocal) _fail('bad local header for ${e.name}');
      final nameLength = _u16(at + 26);
      final extraLength = _u16(at + 28);
      final nameAt = at + _localSize;
      final extraAt = nameAt + nameLength;
      final dataAt = extraAt + extraLength;
      if (dataAt > cdOffset) _fail('local header of ${e.name} overruns');
      final localName = Uint8List.sublistView(bytes, nameAt, extraAt);
      if (_u16(at + 4) != e.versionNeeded ||
          _u16(at + 6) != e.flags ||
          _u16(at + 8) != e.method ||
          _u32(at + 14) != e.crc32 ||
          _u32(at + 18) != e.compressedSize ||
          _u32(at + 22) != e.uncompressedSize ||
          !_sameBytes(localName, e.nameBytes)) {
        _fail('local header of ${e.name} disagrees with the central directory');
      }
      _checkExtra(extraAt, extraLength);
      final dataEnd = dataAt + e.compressedSize;
      if (dataEnd > cdOffset) _fail('data of ${e.name} overruns');
      e.dataOffset = dataAt;
      expected = dataEnd;
    }
    if (expected != cdOffset) {
      _fail('unaccounted bytes before the central directory');
    }
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Produces an entry's uncompressed bytes lazily, one bounded chunk at a
/// time: the next input slice is inflated only after the consumer has taken
/// every chunk of the previous one, so stopping the iteration stops the
/// inflation.
class _EntryInflater {
  _EntryInflater(this.archive, this.entry);

  final Uint8List archive;
  final _Entry entry;

  Iterable<Uint8List> chunks() sync* {
    final start = entry.dataOffset;
    final end = start + entry.compressedSize;
    if (entry.method == _methodStored) {
      for (var p = start; p < end; p += archiveInflateInputSliceBytes) {
        yield Uint8List.sublistView(
          archive,
          p,
          math.min(p + archiveInflateInputSliceBytes, end),
        );
      }
      return;
    }
    final filter = RawZLibFilter.inflateFilter(raw: true);
    for (var p = start; p < end; p += archiveInflateInputSliceBytes) {
      _guard(
        () => filter.process(
          archive,
          p,
          math.min(p + archiveInflateInputSliceBytes, end),
        ),
      );
      while (true) {
        final out = _guard(() => filter.processed(flush: false));
        if (out == null) break;
        if (out.isNotEmpty) yield _bytes(out);
      }
    }
    while (true) {
      final out = _guard(() => filter.processed(end: true));
      if (out == null) break;
      if (out.isNotEmpty) yield _bytes(out);
    }
  }

  static Uint8List _bytes(List<int> out) =>
      out is Uint8List ? out : Uint8List.fromList(out);

  T _guard<T>(T Function() step) {
    try {
      return step();
    } on Exception catch (e) {
      throw PackageException.single(
        _unreadable(
          '${entry.name} has a corrupt deflate stream ($e)',
          field: entry.name,
        ),
      );
    }
  }
}
