/// Where a package to install comes from (task 5.4 of add-plugin-runtime;
/// design D14, D15).
///
/// An [InstallSource] only produces the package's bytes as a stream; it
/// never decides anything about trust. Every check runs on the bytes the
/// installer stages (design D14: "Trust never comes from the URL").
///
/// This task supplies the local package file ([PackageFileSource]) and an
/// in-memory package ([PackageBytesSource], for a file shared to the app as
/// bytes). Later tasks add sources by implementing [InstallSource]:
/// bundled packages (5.5, kind [InstallSourceKind.bundled]), HTTPS URLs
/// through the package fetcher (5.14/5.15, kind [InstallSourceKind.url]),
/// repository releases (5.16, kind [InstallSourceKind.repo]) and the
/// unpacked manifest-link form (5.22-5.25, kind [InstallSourceKind.url] or
/// [InstallSourceKind.repo]; its adapter turns the unpacked files into one
/// archive stream or, later, hands the installer a staged package).
library;

import 'dart:io';
import 'dart:typed_data';

import '../policy.dart';

/// The kind of an install source, as stored in `plugin_installs.source_kind`
/// (design D14: `{ kind: bundled | repo | url | file, value }`).
enum InstallSourceKind {
  /// A first-party package shipped inside the app binary.
  bundled('bundled'),

  /// The latest release of a GitHub repository. The stored value is the
  /// repository address the user gave, without userinfo, query string and
  /// fragment (the resolver of task 5.16 supplies it as the source's
  /// `origin`); it is the update source.
  repo('repo'),

  /// An HTTPS package or manifest link. The stored value is the link
  /// without userinfo, query string and fragment (`displayPackageUrl`); it
  /// is the update source.
  url('url'),

  /// A package file opened on the device. The stored value is the file name
  /// only. A file has no update source.
  file('file');

  const InstallSourceKind(this.wireName);

  /// The stored name.
  final String wireName;

  /// The kind stored as [name], or null.
  static InstallSourceKind? fromWireName(String name) {
    for (final kind in values) {
      if (kind.wireName == name) return kind;
    }
    return null;
  }

  /// Whether Golpo contacts the source again to look for updates (the
  /// consent screen discloses it: spec, "Update source disclosed").
  bool get checksForUpdates =>
      this == InstallSourceKind.repo || this == InstallSourceKind.url;
}

/// A package to install.
abstract interface class InstallSource {
  /// What kind of source this is (gated in App Store-safe mode, stored as
  /// the update source).
  InstallSourceKind get kind;

  /// The source's address as stored and shown: a file name, a URL or a
  /// repository address. Already bounded by [boundedOrigin].
  String get origin;

  /// The package archive's bytes. Called at most once per install. The
  /// installer enforces the archive size limit while reading, whatever the
  /// source claims, and cancels the stream on refusal or cancellation.
  Stream<List<int>> open();
}

/// A `.golpo` file on the device.
final class PackageFileSource implements InstallSource {
  PackageFileSource(this.file) : origin = boundedOrigin(_baseName(file.path));

  /// The package file.
  final File file;

  @override
  InstallSourceKind get kind => InstallSourceKind.file;

  /// The file name only: the full path can name the user's folders and says
  /// nothing about updates (files are updated by hand).
  @override
  final String origin;

  @override
  Stream<List<int>> open() => file.openRead();
}

/// A package held in memory (a file shared to the app as bytes). The bytes
/// are copied, so the caller changing its buffer cannot alter what is read.
final class PackageBytesSource implements InstallSource {
  PackageBytesSource(List<int> bytes, {String name = ''})
    : _bytes = Uint8List.fromList(bytes),
      origin = boundedOrigin(name);

  final Uint8List _bytes;

  @override
  InstallSourceKind get kind => InstallSourceKind.file;

  @override
  final String origin;

  @override
  Stream<List<int>> open() => Stream.value(Uint8List.fromList(_bytes));
}

String _baseName(String path) {
  final parts = path.split(RegExp(r'[/\\]'));
  return parts.isEmpty ? '' : parts.last;
}

/// [text] without control, bidirectional-formatting or zero-width
/// characters, cut to [maxChars] characters (an ellipsis marks a cut).
/// Used for every plugin- or source-controlled string the installer stores
/// for display or puts in a consent request.
String boundedDisplayText(String text, int maxChars) {
  final kept = <int>[
    for (final r in text.runes)
      if (!_isHiddenOrControl(r)) r,
  ];
  if (kept.length <= maxChars) return String.fromCharCodes(kept);
  return '${String.fromCharCodes(kept.take(maxChars - 1))}\u2026';
}

/// [origin] bounded for storage and display ([maxInstallOriginChars]).
String boundedOrigin(String origin) =>
    boundedDisplayText(origin, maxInstallOriginChars);

bool _isHiddenOrControl(int r) =>
    r < 0x20 ||
    (r >= 0x7F && r <= 0x9F) ||
    r == 0x00AD || // soft hyphen
    r == 0x061C || // Arabic letter mark
    r == 0x180E || // Mongolian vowel separator
    (r >= 0x200B && r <= 0x200F) || // zero-width, LRM, RLM
    (r >= 0x2028 && r <= 0x202E) || // separators, embeddings, overrides
    (r >= 0x2060 && r <= 0x2069) || // word joiner, invisible ops, isolates
    r == 0xFEFF || // byte order mark
    (r >= 0xFFF9 && r <= 0xFFFB); // interlinear annotation
