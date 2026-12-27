/// "Find the file" for a linked book (add-library design L7): the picked
/// documents are linked in place of the missing ones, nothing is copied.
library;

import '../availability/library_availability.dart';
import '../import/import_cancel_token.dart';
import '../import/import_rejection.dart';
import '../library_repository.dart';
import '../linked/document_access.dart';
import '../linked/grant_releaser.dart';
import '../linked/linked_document_reader.dart';
import '../metadata_reader.dart';
import '../models.dart';
import 'library_relocator.dart';

/// Links the documents the user picks again to the missing parts of a linked
/// book. Used through [LibraryRelocator.relocateLinked].
///
/// What is checked for a picked file, in order: it is a supported audio
/// format and the same format as the part; its name equals the part's, or its
/// duration is within [durationTolerance] of the stored one; and its size
/// equals the stored size. A pick that fails the name-or-duration test or
/// the size test is [RelocateNeedsConfirmation] until the user confirms it.
/// For a picked folder (a tree) parts are matched by display path (the path
/// below the folder) and checked for size.
///
/// On success the part gets the new document and grant (part id, duration,
/// chapters, progress and metadata stay), then every old grant that no part
/// refers to any more is released through [GrantReleaser], the same path
/// delete uses. A failure leaves the book as it was.
final class LinkedRelocator {
  LinkedRelocator({
    required LibraryRepository repository,
    required this._documents,
    required this._reader,
    required Duration durationTolerance,
    this._availability,
  }) : _repo = repository,
       _tolerance = durationTolerance,
       _grants = GrantReleaser(repository, _documents);

  final LibraryRepository _repo;
  final DocumentAccess? _documents;
  final LinkedDocumentReader? _reader;
  final Duration _tolerance;
  final LibraryAvailability? _availability;
  final GrantReleaser _grants;

  /// See [LibraryRelocator.relocateLinked].
  Future<RelocateReport> relocate({
    required String bookId,
    required List<String> documentUris,
    required String? treeUri,
    required Set<String> confirmed,
    required ImportCancelToken token,
  }) async {
    final details = await _repo.getBook(bookId);
    if (details == null) {
      return const RelocateReport(bookFound: false, items: []);
    }
    final documents = _documents;
    final names = treeUri != null ? [treeUri] : documentUris;
    RelocateReport failed(RejectionReason reason) => RelocateReport(
      bookFound: true,
      items: [
        for (final n in names)
          RelocateItem(
            sourcePath: n,
            fileName: _baseName(n),
            outcome: RelocateFailed(reason),
          ),
      ],
    );
    if (documents == null) return failed(RejectionReason.otherError);

    final List<BookFile> missing;
    try {
      missing = await _missingLinked(details, documents);
    } on Object {
      return failed(RejectionReason.otherError);
    }
    final links = <int, ({LinkedLocation link, int sizeBytes})>{};
    final items = <RelocateItem>[];
    try {
      if (treeUri != null) {
        await _matchTree(
          documents,
          treeUri,
          missing,
          confirmed,
          token,
          links,
          items,
        );
      } else {
        await _matchFiles(
          documents,
          documentUris,
          missing,
          confirmed,
          token,
          links,
          items,
        );
      }
    } on Object {
      return failed(RejectionReason.otherError);
    }
    if (links.isNotEmpty) {
      final oldGrants = <String>{
        for (final f in details.files)
          if (links.containsKey(f.index) && f.link != null) f.link!.grantUri,
      };
      try {
        await _repo.relinkParts(bookId, links);
      } on Object {
        return RelocateReport(
          bookFound: true,
          items: [
            for (final i in items)
              i.outcome is RelocatedPart
                  ? RelocateItem(
                      sourcePath: i.sourcePath,
                      fileName: i.fileName,
                      outcome: const RelocateFailed(RejectionReason.otherError),
                    )
                  : i,
          ],
        );
      }
      await _grants.releaseUnused(oldGrants);
      try {
        await _availability?.checkBook(bookId);
      } on Object {
        // The next check (scan or tap) updates the row.
      }
    }
    return RelocateReport(bookFound: true, items: items);
  }

  /// The linked parts whose document cannot be read now (access removed,
  /// document gone, or its content only in a cloud service). Copied parts of a mixed book are not handled here.
  Future<List<BookFile>> _missingLinked(
    BookDetails details,
    DocumentAccess documents,
  ) async {
    final linked = [
      for (final f in details.files)
        if (f.link != null) f,
    ];
    if (linked.isEmpty) return const [];
    final held = {for (final g in await documents.persistedGrants()) g.uri};
    final uris = {
      for (final f in linked)
        if (held.contains(f.link!.grantUri)) f.link!.documentUri,
    }.toList();
    final stats = <String, DocumentStat>{};
    if (uris.isNotEmpty) {
      final answers = await documents.stat(uris);
      for (var i = 0; i < uris.length && i < answers.length; i++) {
        stats[uris[i]] = answers[i];
      }
    }
    return [
      for (final f in linked)
        if (!held.contains(f.link!.grantUri) ||
            !(stats[f.link!.documentUri]?.isReadable ?? false))
          f,
    ];
  }

  Future<void> _matchFiles(
    DocumentAccess documents,
    List<String> uris,
    List<BookFile> missing,
    Set<String> confirmed,
    ImportCancelToken token,
    Map<int, ({LinkedLocation link, int sizeBytes})> links,
    List<RelocateItem> items,
  ) async {
    final stats = uris.isEmpty
        ? const <DocumentStat>[]
        : await documents.stat(uris);
    final claimed = <int>{};
    final assigned = <int, BookFile>{};
    String nameOf(int i) =>
        (i < stats.length ? stats[i].displayName : null) ?? _baseName(uris[i]);
    for (var i = 0; i < uris.length; i++) {
      final name = nameOf(i).toLowerCase();
      for (final part in missing) {
        if (!claimed.contains(part.index) &&
            (part.link!.displayName.toLowerCase() == name ||
                _baseName(part.relativePath).toLowerCase() == name)) {
          claimed.add(part.index);
          assigned[i] = part;
          break;
        }
      }
    }
    if (uris.length == 1 && assigned.isEmpty && missing.isNotEmpty) {
      if (missing.length == 1) {
        assigned[0] = missing.single;
      } else {
        final duration = await _durationOf(documents, uris.single, nameOf(0));
        final close = [
          for (final part in missing)
            if (duration != null && _closeEnough(duration, part)) part,
        ];
        if (close.length == 1) assigned[0] = close.single;
      }
    }
    for (var i = 0; i < uris.length; i++) {
      final uri = uris[i];
      final name = nameOf(i);
      RelocateOutcome outcome;
      final part = assigned[i];
      if (part == null) {
        outcome = const RelocateUnmatched();
      } else if (token.isCancelled) {
        outcome = const RelocateCancelled();
      } else {
        outcome = await _linkOne(
          documents,
          part,
          uri,
          i < stats.length ? stats[i] : null,
          confirmed.contains(uri),
          links,
        );
      }
      items.add(
        RelocateItem(sourcePath: uri, fileName: name, outcome: outcome),
      );
    }
  }

  Future<RelocateOutcome> _linkOne(
    DocumentAccess documents,
    BookFile part,
    String uri,
    DocumentStat? stat,
    bool confirmed,
    Map<int, ({LinkedLocation link, int sizeBytes})> links,
  ) async {
    final name = stat?.displayName ?? _baseName(uri);
    if (stat == null || !stat.isOk) {
      return RelocateRejected(
        stat?.error == DocumentErrorKind.notFound
            ? RejectionReason.fileMissing
            : RejectionReason.unreadableSource,
        '"$name" cannot be read.',
      );
    }
    if (!stat.downloaded) {
      return RelocateRejected(
        RejectionReason.notDownloaded,
        '"$name" is not downloaded to this device.',
      );
    }
    final format = AudioFormat.fromExtension(name);
    if (format == null) {
      return RelocateRejected(
        RejectionReason.unsupportedFormat,
        '"$name" is not a supported audio file.',
      );
    }
    final storedFormat = AudioFormat.fromExtension(part.link!.displayName);
    if (storedFormat != null && storedFormat != format) {
      return RelocateRejected(
        RejectionReason.otherError,
        '"$name" is a different kind of audio file from the one it would '
        'replace (${storedFormat.name}).',
      );
    }
    final sizeBytes = stat.sizeBytes ?? 0;
    if (!confirmed) {
      final sameName =
          part.link!.displayName.toLowerCase() == name.toLowerCase();
      if (!sameName) {
        final duration = await _durationOf(documents, uri, name);
        if (duration == null || !_closeEnough(duration, part)) {
          return RelocateNeedsConfirmation(part.index);
        }
      }
      if (part.sizeBytes > 0 && sizeBytes != part.sizeBytes) {
        return RelocateNeedsConfirmation(part.index);
      }
    }
    try {
      await documents.takeGrant(uri);
    } on Object {
      return const RelocateFailed(RejectionReason.unreadableSource);
    }
    links[part.index] = (
      link: LinkedLocation(
        documentUri: uri,
        grantUri: uri,
        displayName: name,
        modifiedAt: DateTime.fromMillisecondsSinceEpoch(
          stat.lastModifiedMs ?? 0,
          isUtc: true,
        ),
      ),
      sizeBytes: sizeBytes,
    );
    return RelocatedPart(part.index);
  }

  Future<void> _matchTree(
    DocumentAccess documents,
    String treeUri,
    List<BookFile> missing,
    Set<String> confirmed,
    ImportCancelToken token,
    Map<int, ({LinkedLocation link, int sizeBytes})> links,
    List<RelocateItem> items,
  ) async {
    final entries = [
      for (final e in await documents.listTree(treeUri))
        if (!e.isDirectory) e,
    ];
    final byPath = <String, DocumentEntry>{};
    for (final e in entries) {
      byPath.putIfAbsent(e.relativePath.toLowerCase(), () => e);
    }
    var grantTaken = false;
    for (final part in missing) {
      final entry = byPath[part.relativePath.toLowerCase()];
      if (entry == null) {
        items.add(
          RelocateItem(
            sourcePath: treeUri,
            fileName: part.relativePath,
            outcome: const RelocateUnmatched(),
          ),
        );
        continue;
      }
      final RelocateOutcome outcome;
      // Null when only the cloud service knows it: nothing to compare then.
      final size = entry.sizeBytes ?? part.sizeBytes;
      if (token.isCancelled) {
        outcome = const RelocateCancelled();
      } else if (!confirmed.contains(entry.uri) &&
          part.sizeBytes > 0 &&
          size != part.sizeBytes) {
        outcome = RelocateNeedsConfirmation(part.index);
      } else {
        if (!grantTaken) {
          try {
            await documents.takeGrant(treeUri);
            grantTaken = true;
          } on Object {
            items.add(
              RelocateItem(
                sourcePath: entry.uri,
                fileName: part.relativePath,
                outcome: const RelocateFailed(RejectionReason.unreadableSource),
              ),
            );
            continue;
          }
        }
        links[part.index] = (
          link: LinkedLocation(
            documentUri: entry.uri,
            grantUri: treeUri,
            displayName: entry.displayName,
            modifiedAt: DateTime.fromMillisecondsSinceEpoch(
              entry.lastModifiedMs ?? 0,
              isUtc: true,
            ),
          ),
          sizeBytes: size,
        );
        outcome = RelocatedPart(part.index);
      }
      items.add(
        RelocateItem(
          sourcePath: entry.uri,
          fileName: part.relativePath,
          outcome: outcome,
        ),
      );
    }
  }

  Future<Duration?> _durationOf(
    DocumentAccess documents,
    String uri,
    String name,
  ) async {
    final reader = _reader;
    final format = AudioFormat.fromExtension(name);
    if (reader == null || format == null) return null;
    OpenedDocument? opened;
    try {
      opened = await documents.open(uri);
      return (await reader.readMetadata(uri, opened, format)).duration;
    } on Object {
      return null;
    } finally {
      if (opened != null) {
        try {
          await documents.close(opened.handle);
        } on Object {
          // Closing twice or a dead handle is harmless.
        }
      }
    }
  }

  bool _closeEnough(Duration duration, BookFile part) {
    if (part.durationMs <= 0) return false;
    final stored = Duration(milliseconds: part.durationMs);
    return (duration - stored).abs() <= _tolerance;
  }

  static String _baseName(String path) {
    final i = path.lastIndexOf(RegExp(r'[/\\:]'));
    return i < 0 ? path : path.substring(i + 1);
  }
}
