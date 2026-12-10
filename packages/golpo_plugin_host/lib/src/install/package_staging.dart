/// Rules shared by every reader that stages a plugin package: the archive
/// reader (task 1.7) and the unpacked-source adapter (task 1.14). Both take
/// the file names, the manifest's bundle and icon names, the content checks
/// and the staged-file creation from here, which is what makes them stage
/// the same files identically (design D15). Not exported: internal to the
/// install pipeline.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

import '../policy.dart';
import 'archive_reader.dart';

final _flatFileName = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

/// Whether [name] is a single flat file name that may be staged: ASCII from
/// `[A-Za-z0-9._-]`, starting with a letter or digit, at most
/// [maxPackageFileNameLength] characters.
bool isFlatPackageFileName(String name) =>
    name.length <= maxPackageFileNameLength && _flatFileName.hasMatch(name);

/// Whether [name] is, ignoring case, one of the fixed package file names a
/// bundle or icon may not take.
bool isReservedPackageFileName(String name) {
  final lower = name.toLowerCase();
  return lower == manifestEntryName || lower == signatureEntryName;
}

/// Renders a name for an error field: control and invisible characters are
/// escaped so a hostile name cannot forge log lines or UI text.
String printablePackageName(String name) {
  final b = StringBuffer();
  for (final r in name.runes) {
    if (isForbiddenNameRune(r)) {
      b.write('\\u{${r.toRadixString(16)}}');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// Control, bidirectional-formatting and zero-width characters.
bool isForbiddenNameRune(int r) =>
    r < 0x20 ||
    (r >= 0x7F && r <= 0x9F) ||
    (r >= 0x200B && r <= 0x200F) ||
    (r >= 0x202A && r <= 0x202E) ||
    (r >= 0x2066 && r <= 0x2069) ||
    r == 0xFEFF;

/// `package.unsafe-path` for [name].
PackageError unsafePathError(String name, String why) => PackageError(
  PackageErrorCode.packageUnsafePath,
  field: printablePackageName(name),
  detail: why,
);

/// `package.unexpected-entry` for [name].
PackageError unexpectedEntryError(String name, String why) => PackageError(
  PackageErrorCode.packageUnexpectedEntry,
  field: printablePackageName(name),
  detail: why,
);

/// The `bundle.file` and `icon.file` strings of a manifest, read strictly;
/// their shape is checked by [checkPackageFileNames].
({String bundle, String? icon}) readManifestFileNames(Uint8List bytes) {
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
  final icon = _fileField(json, 'icon', required: false);
  return (bundle: bundle, icon: icon);
}

/// The bundle must be a single file name ending in `.js`
/// (`package.bundle-path-invalid`) and the icon a single file name ending in
/// `.png` or `.svg`, other than the bundle ignoring case
/// (`manifest.invalid-field`).
void checkPackageFileNames(({String bundle, String? icon}) names) {
  final bundle = names.bundle;
  if (!isFlatPackageFileName(bundle) ||
      !bundle.endsWith('.js') ||
      isReservedPackageFileName(bundle)) {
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
  final icon = names.icon;
  if (icon != null &&
      (!isFlatPackageFileName(icon) ||
          !(icon.endsWith('.png') || icon.endsWith('.svg')) ||
          isReservedPackageFileName(icon) ||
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

/// Content checks on the first bytes of a staged file: no nested archives
/// or native binaries anywhere, and icons must be PNG or SVG.
void checkStagedContent(String name, Uint8List head, StagedRole role) {
  final kind = _embeddedFormat(head);
  if (kind != null) {
    throw PackageException.single(
      unexpectedEntryError(
        name,
        'the entry is a $kind, which a package cannot hold',
      ),
    );
  }
  if (role == StagedRole.icon) {
    final ok = name.endsWith('.png') ? _isPng(head) : _isSvgStart(head);
    if (!ok) {
      throw PackageException.single(
        unexpectedEntryError(name, 'the icon is not a PNG or SVG image'),
      );
    }
  }
}

/// Creates `<staging>/<name>` exclusively and re-checks that it resolves to
/// a regular file directly inside the staging directory.
Future<File> createStagedFile(String stagingReal, String name) async {
  // Names were checked to be flat, but check again at the point of use.
  if (!isFlatPackageFileName(name)) {
    throw PackageException.single(
      unsafePathError(name, 'not a single file name at staging time'),
    );
  }
  final file = File('$stagingReal${Platform.pathSeparator}$name');
  await file.create(exclusive: true);
  final type = await FileSystemEntity.type(file.path, followLinks: false);
  final real = await file.resolveSymbolicLinks();
  if (type != FileSystemEntityType.file ||
      File(real).parent.path != stagingReal) {
    throw PackageException.single(
      unsafePathError(name, 'staged file does not resolve inside staging'),
    );
  }
  return File(real);
}

/// Final audit: the staging directory holds exactly [files].
Future<void> auditStagingDirectory(
  String stagingReal,
  List<StagedFile> files,
) async {
  final listed = await Directory(stagingReal)
      .list(followLinks: false)
      .map((e) => e.path)
      .toList();
  final expected = {for (final f in files) f.path};
  if (listed.length != expected.length || !listed.every(expected.contains)) {
    throw StateError('staging directory content changed during extraction');
  }
}

/// Deletes [dir] if it exists, ignoring file system errors (the caller still
/// reports the original failure).
Future<void> removeStagingQuietly(Directory dir) async {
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
