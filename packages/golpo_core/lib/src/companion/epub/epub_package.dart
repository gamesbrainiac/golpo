/// The result types of the EPUB package reader (add-companion-texts task
/// 2.3). Immutable values; nothing here reads a file.
library;

import '../ingest/sniff.dart' show TextRefusal;
import '../model/text_model.dart' show TextChapterRef;

/// Why a package could not be read at all.
enum EpubPackageProblem {
  /// `META-INF/container.xml` is not in the archive.
  containerMissing(TextRefusal.corrupt),

  /// The container is not well formed or names no package document.
  containerMalformed(TextRefusal.corrupt),

  /// The package document is not in the archive.
  packageMissing(TextRefusal.corrupt),

  /// The package document is not well formed or has no manifest or spine.
  packageMalformed(TextRefusal.corrupt),

  /// A document over [CompanionTextLimits.maxEpubXmlBytes], or a manifest or
  /// spine over its limit.
  overLimit(TextRefusal.archiveLimits),

  /// A path that is absolute, leaves the archive root or cannot be decoded.
  unsafePath(TextRefusal.unsafe),

  /// A DOCTYPE with an internal subset (entity definitions).
  xmlDeclarations(TextRefusal.corrupt),

  /// Nothing readable is left in the spine.
  emptySpine(TextRefusal.corrupt),

  /// A file could not be read.
  unreadable(TextRefusal.unreadable);

  const EpubPackageProblem(this.refusal);

  /// The user-facing refusal.
  final TextRefusal refusal;
}

/// What the reader decided.
sealed class EpubPackageResult {
  const EpubPackageResult();
}

/// The package was read.
final class EpubPackageRead extends EpubPackageResult {
  const EpubPackageRead(this.package);

  final EpubPackage package;
}

/// The package was refused.
final class EpubPackageRefused extends EpubPackageResult {
  const EpubPackageRefused(this.problem, this.detail);

  final EpubPackageProblem problem;

  /// English detail for logs; never shown to the user.
  final String detail;

  TextRefusal get reason => problem.refusal;

  @override
  String toString() => 'EpubPackageRefused(${problem.name}: $detail)';
}

/// One manifest item. [path] is the archive path its href resolves to, or
/// null when the href is remote, unsafe or not in the archive.
final class EpubManifestItem {
  const EpubManifestItem({
    required this.id,
    required this.href,
    required this.mediaType,
    required this.properties,
    required this.path,
  });

  final String id;
  final String href;
  final String mediaType;
  final Set<String> properties;
  final String? path;

  @override
  String toString() => 'EpubManifestItem($id, $path)';
}

/// One content document of the spine, in reading order.
final class EpubSpineDocument {
  const EpubSpineDocument({
    required this.manifestId,
    required this.path,
    required this.mediaType,
    required this.linear,
    required this.chapterId,
    required this.title,
  });

  /// The manifest id.
  final String manifestId;

  /// The archive path of the document.
  final String path;

  final String mediaType;

  /// False for `linear="no"` (a document outside the main reading order):
  /// it can be linked to but is not a chapter of its own.
  final bool linear;

  /// The stable chapter id: the manifest id with every character outside
  /// `A-Za-z0-9_-` replaced by `_`, cut to 56 characters, made unique.
  final String chapterId;

  /// The chapter title: the first contents entry that targets the document,
  /// else its first heading or title, else "Chapter N".
  final String title;

  @override
  String toString() => 'EpubSpineDocument($chapterId, $path)';
}

/// One entry of the table of contents.
final class EpubContentsEntry {
  const EpubContentsEntry({
    required this.title,
    required this.depth,
    required this.spineIndex,
    required this.chapterId,
    this.fragment,
  });

  /// Plain text, whitespace collapsed, at most
  /// [CompanionTextLimits.maxEpubTitleChars] characters.
  final String title;

  /// 0 for a top-level entry.
  final int depth;

  /// Index into [EpubPackage.spine] of the target document.
  final int spineIndex;

  /// [EpubSpineDocument.chapterId] of the target.
  final String chapterId;

  /// The fragment of the target (no `#`), or null.
  final String? fragment;

  @override
  bool operator ==(Object other) =>
      other is EpubContentsEntry &&
      other.title == title &&
      other.depth == depth &&
      other.spineIndex == spineIndex &&
      other.fragment == fragment;

  @override
  int get hashCode => Object.hash(title, depth, spineIndex, fragment);

  @override
  String toString() => 'EpubContentsEntry($title, $chapterId#$fragment)';
}

/// Where the contents list came from.
enum EpubContentsSource {
  /// The EPUB 3 navigation document.
  navigationDocument,

  /// The EPUB 2 NCX.
  ncx,

  /// Neither was usable: one entry per linear spine document.
  spine,
}

/// A parsed EPUB package: what the later conversion stages read.
final class EpubPackage {
  const EpubPackage({
    required this.version,
    required this.packagePath,
    required this.title,
    required this.language,
    required this.identifier,
    required this.authors,
    required this.fixedLayout,
    required this.manifest,
    required this.spine,
    required this.contents,
    required this.contentsSource,
    required this.coverImagePath,
    required this.warnings,
  });

  /// The `version` of the package element ("2.0", "3.0"), "" when absent.
  final String version;

  /// Archive path of the package document; hrefs are relative to it.
  final String packagePath;

  final String? title;
  final String? language;
  final String? identifier;

  /// The `dc:creator` values joined with ", ", "" when there are none.
  final String authors;

  /// True when the package declares `rendition:layout` pre-paginated. The
  /// design renders such a book as reflowable text from its content
  /// documents, so this is information, not a refusal.
  final bool fixedLayout;

  final List<EpubManifestItem> manifest;

  /// The content documents of the spine in reading order.
  final List<EpubSpineDocument> spine;

  /// The table of contents, flattened in document order with a depth.
  final List<EpubContentsEntry> contents;

  final EpubContentsSource contentsSource;

  /// Archive path of the declared cover image, or null.
  final String? coverImagePath;

  /// Non-fatal findings, English, for logs.
  final List<String> warnings;

  /// One chapter per linear spine document, in reading order, mapped onto
  /// the text model. [TextChapterRef.blockCount] is 0: the converter, which
  /// knows the blocks, replaces it.
  List<TextChapterRef> get chapters => [
    for (final d in spine)
      if (d.linear)
        TextChapterRef(id: d.chapterId, title: d.title, blockCount: 0),
  ];
}
