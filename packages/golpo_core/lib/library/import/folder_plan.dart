/// Turning a directory tree into an import plan: books and library folders.
///
/// Pure functions on in-memory trees, so the rules are testable without a
/// file system. [scanFolder] (in `folder_scan.dart`) builds the tree.
library;

import '../metadata_reader.dart';
import 'natural_sort.dart';

/// Bounds that keep a hostile or enormous folder from running away.
final class FolderImportLimits {
  const FolderImportLimits({
    this.maxDepth = 8,
    this.maxEntries = 20000,
    this.ignoreDeeper = false,
  });

  /// When true, folders below [maxDepth] are left out of a document tree
  /// listing instead of failing it (the watched folder lists only its top
  /// level and ignores everything nested).
  final bool ignoreDeeper;

  /// Deepest nesting below the selected folder (the selected folder is
  /// depth 0).
  final int maxDepth;

  /// Most directory entries (files, links and folders) looked at.
  final int maxEntries;
}

/// Why a folder could not be planned.
enum FolderScanErrorKind {
  /// The path is missing or is not a directory.
  notAFolder,

  /// The folder cannot be read.
  unreadable,

  /// Nesting is deeper than [FolderImportLimits.maxDepth].
  tooDeep,

  /// More entries than [FolderImportLimits.maxEntries].
  tooManyEntries,
}

/// Thrown by [scanFolder] and [planFolderImport].
final class FolderScanException implements Exception {
  const FolderScanException(this.kind, this.message, {this.path});

  /// Machine-readable reason.
  final FolderScanErrorKind kind;

  /// Human-readable detail for logs.
  final String message;

  /// The folder concerned, when known.
  final String? path;

  @override
  String toString() => 'FolderScanException(${kind.name}): $message';
}

/// A non-folder entry of a scanned directory.
final class ScannedFile {
  const ScannedFile({
    required this.name,
    required this.path,
    required this.sizeBytes,
    this.isSymlink = false,
    this.isOther = false,
  });

  /// Base name.
  final String name;

  /// Absolute path.
  final String path;

  /// Size in bytes.
  final int sizeBytes;

  /// A symbolic link (never followed).
  final bool isSymlink;

  /// A socket, device or other non-regular entry.
  final bool isOther;
}

/// A scanned directory with its files and sub-directories (any order).
final class ScannedFolder {
  const ScannedFolder({
    required this.name,
    required this.path,
    this.files = const [],
    this.folders = const [],
  });

  /// Base name.
  final String name;

  /// Absolute path.
  final String path;

  /// Non-directory entries.
  final List<ScannedFile> files;

  /// Sub-directories (symlinks to directories are in [files] as links).
  final List<ScannedFolder> folders;
}

/// Why an entry was left out of the plan.
enum IgnoreReason {
  /// Name starts with a dot (`.DS_Store`, `._file`, `.git`).
  hidden,

  /// Operating-system litter (`__MACOSX`, `Thumbs.db`, `desktop.ini`).
  systemFile,

  /// A symbolic link; links are never followed.
  symlink,

  /// A socket, device or other non-regular entry.
  specialFile,

  /// A supported audio file with no bytes.
  emptyFile,

  /// A file that is not supported audio (text, images, other formats).
  notAudio,

  /// A sub-folder without any audio inside.
  noAudioInside,
}

/// An entry the plan leaves out, with the reason, for the report.
final class IgnoredEntry {
  const IgnoredEntry(this.path, this.reason);

  /// Absolute path.
  final String path;

  /// Why it was left out.
  final IgnoreReason reason;

  @override
  String toString() => 'IgnoredEntry($path, ${reason.name})';
}

/// One audio file of a planned book.
final class PlannedPart {
  const PlannedPart({
    required this.name,
    required this.path,
    required this.sizeBytes,
  });

  /// Base name.
  final String name;

  /// Absolute source path.
  final String path;

  /// Size in bytes.
  final int sizeBytes;
}

/// A book or a library folder in an import plan.
sealed class PlannedItem {
  const PlannedItem(this.title);

  /// Book title fallback or folder title: the directory name.
  final String title;
}

/// One multi-file book, parts in play order.
final class PlannedBook extends PlannedItem {
  const PlannedBook({
    required String title,
    required this.parts,
    this.coverFilePath,
  }) : super(title);

  /// Audio files in play order.
  final List<PlannedPart> parts;

  /// Image file to use as cover when the audio has none, or null.
  final String? coverFilePath;
}

/// A library folder holding planned books and folders in display order.
final class PlannedFolder extends PlannedItem {
  const PlannedFolder({required String title, required this.children})
    : super(title);

  /// Children in display order.
  final List<PlannedItem> children;
}

/// The result of planning: what to create and what was left out.
final class FolderImportPlan {
  const FolderImportPlan({required this.root, required this.ignored});

  /// The planned book or folder; null when the tree holds no audio.
  final PlannedItem? root;

  /// Entries left out, with reasons.
  final List<IgnoredEntry> ignored;

  /// Every planned book, depth first in display order.
  List<PlannedBook> get books {
    final result = <PlannedBook>[];
    void walk(PlannedItem? item) {
      switch (item) {
        case null:
          break;
        case PlannedBook():
          result.add(item);
        case PlannedFolder(:final children):
          children.forEach(walk);
      }
    }

    walk(root);
    return result;
  }
}

/// Names that are operating-system litter, compared lower case.
const _systemNames = {
  '__macosx',
  'thumbs.db',
  'desktop.ini',
  r'$recycle.bin',
  'system volume information',
  'ehthumbs.db',
};

/// Disc and track-group folder names: `CD1`, `Disc 2`, `Disk 03 - Title`.
final _discName = RegExp(
  r'^(cd|disc|disk)[\s._-]*\d+(\b|_|$)',
  caseSensitive: false,
);

/// File names a cover image may have, in precedence order.
const _coverStems = ['cover', 'folder', 'front'];

/// Cover image extensions, in precedence order.
const _coverExtensions = ['jpg', 'jpeg', 'png'];

/// Plans the import of [root].
///
/// Rules (the spec only fixes the first and the last; the rest is the
/// simplest consistent reading, kept here in one place):
/// - A folder whose audio files sit directly in it is ONE book, parts in
///   natural order of file name ([compareFileNamesNaturally]).
/// - A folder with audio-holding sub-folders is a library FOLDER named after
///   it, mirroring the structure; each audio-holding sub-folder is planned
///   the same way, to any depth up to [FolderImportLimits.maxDepth]. Folders
///   without audio anywhere inside are left out.
/// - Mixed content (audio files directly in a folder that also has
///   audio-holding sub-folders): the loose files form one book named after
///   the folder, placed first, followed by the sub-folders.
/// - Disc folders: when every audio-holding sub-folder of a folder is named
///   like `CD1`, `Disc 2` or `Disk 03` and holds audio directly, the whole
///   folder is ONE book: its own loose audio first, then each disc folder in
///   natural order with its files in natural order. With any other
///   audio-holding sub-folder next to them the disc folders are ordinary
///   sub-folders.
/// - A cover image (`cover`, `folder` or `front`; jpg, jpeg or png; any case)
///   in a book's folder is its [PlannedBook.coverFilePath]; for a merged disc
///   book the book folder is searched first, then the disc folders in order.
/// - Left out: hidden entries, operating-system litter, symbolic links and
///   other special files, zero-length audio, non-audio files.
///
/// Throws [FolderScanException] when the tree is deeper or larger than
/// [limits] allows.
FolderImportPlan planFolderImport(
  ScannedFolder root, {
  FolderImportLimits limits = const FolderImportLimits(),
}) {
  final planner = _Planner(limits);
  final item = planner.plan(root, 0);
  return FolderImportPlan(
    root: item,
    ignored: List.unmodifiable(planner.ignored),
  );
}

final class _Planner {
  _Planner(this.limits);

  final FolderImportLimits limits;
  final List<IgnoredEntry> ignored = [];
  int entries = 0;

  PlannedItem? plan(ScannedFolder folder, int depth) {
    if (depth > limits.maxDepth) {
      throw FolderScanException(
        FolderScanErrorKind.tooDeep,
        'The folder is nested deeper than ${limits.maxDepth} levels.',
        path: folder.path,
      );
    }
    entries += folder.files.length + folder.folders.length;
    if (entries > limits.maxEntries) {
      throw FolderScanException(
        FolderScanErrorKind.tooManyEntries,
        'The folder holds more than ${limits.maxEntries} entries.',
        path: folder.path,
      );
    }

    final audio = <ScannedFile>[];
    final images = <ScannedFile>[];
    for (final file in folder.files) {
      final skip = _skipReason(file.name);
      if (skip != null) {
        ignored.add(IgnoredEntry(file.path, skip));
      } else if (file.isSymlink) {
        ignored.add(IgnoredEntry(file.path, IgnoreReason.symlink));
      } else if (file.isOther) {
        ignored.add(IgnoredEntry(file.path, IgnoreReason.specialFile));
      } else if (AudioFormat.fromExtension(file.name) != null &&
          file.name.contains('.')) {
        if (file.sizeBytes <= 0) {
          ignored.add(IgnoredEntry(file.path, IgnoreReason.emptyFile));
        } else {
          audio.add(file);
        }
      } else {
        if (_coverRank(file) != null) {
          images.add(file);
        } else {
          ignored.add(IgnoredEntry(file.path, IgnoreReason.notAudio));
        }
      }
    }
    audio.sort((a, b) => compareFileNamesNaturally(a.name, b.name));

    final subs = <ScannedFolder>[];
    for (final sub in folder.folders) {
      final skip = _skipReason(sub.name);
      if (skip != null) {
        ignored.add(IgnoredEntry(sub.path, skip));
      } else {
        subs.add(sub);
      }
    }
    subs.sort((a, b) => compareNatural(a.name, b.name));
    final planned = <(ScannedFolder, PlannedItem)>[];
    for (final sub in subs) {
      final item = plan(sub, depth + 1);
      if (item == null) {
        ignored.add(IgnoredEntry(sub.path, IgnoreReason.noAudioInside));
      } else {
        planned.add((sub, item));
      }
    }

    final cover = _pickCover(images);
    final looseBook = audio.isEmpty
        ? null
        : PlannedBook(
            title: folder.name,
            parts: [for (final f in audio) _part(f)],
            coverFilePath: cover?.path,
          );
    if (planned.isEmpty) return looseBook;

    final discs = [
      for (final (sub, item) in planned)
        if (item is PlannedBook && _discName.hasMatch(sub.name)) item,
    ];
    if (discs.length == planned.length) {
      // Every sub-folder is a disc folder: one book.
      return PlannedBook(
        title: folder.name,
        parts: [...?looseBook?.parts, for (final disc in discs) ...disc.parts],
        coverFilePath:
            cover?.path ??
            discs
                .map((d) => d.coverFilePath)
                .firstWhere((p) => p != null, orElse: () => null),
      );
    }
    return PlannedFolder(
      title: folder.name,
      children: [?looseBook, for (final (_, item) in planned) item],
    );
  }

  PlannedPart _part(ScannedFile f) =>
      PlannedPart(name: f.name, path: f.path, sizeBytes: f.sizeBytes);

  ScannedFile? _pickCover(List<ScannedFile> images) {
    ScannedFile? best;
    (int, int)? bestRank;
    for (final image in images) {
      final rank = _coverRank(image)!;
      final better =
          bestRank == null ||
          rank.$1 < bestRank.$1 ||
          (rank.$1 == bestRank.$1 && rank.$2 < bestRank.$2) ||
          (rank == bestRank &&
              best != null &&
              compareNatural(image.name, best.name) < 0);
      if (better) {
        best = image;
        bestRank = rank;
      }
    }
    return best;
  }
}

/// (stem rank, extension rank) when [file] can be a cover image.
(int, int)? _coverRank(ScannedFile file) {
  if (file.sizeBytes <= 0) return null;
  final dot = file.name.lastIndexOf('.');
  if (dot <= 0) return null;
  final stem = file.name.substring(0, dot).toLowerCase();
  final ext = file.name.substring(dot + 1).toLowerCase();
  final s = _coverStems.indexOf(stem);
  final e = _coverExtensions.indexOf(ext);
  return s < 0 || e < 0 ? null : (s, e);
}

IgnoreReason? _skipReason(String name) {
  if (name.startsWith('.')) return IgnoreReason.hidden;
  if (_systemNames.contains(name.toLowerCase())) return IgnoreReason.systemFile;
  return null;
}
