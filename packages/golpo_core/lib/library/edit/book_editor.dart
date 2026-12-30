/// The one path that edits a book's title, author and cover (add-library
/// task 3.11): the edit screen and the plugin candidate sheet (PLG-810) both
/// call [BookEditor.edit].
library;

import 'dart:typed_data';

import '../book_metadata.dart';
import '../cover_reencoder.dart';
import '../import/import_file_system.dart';
import '../import/import_pipeline.dart';
import '../library_repository.dart';
import '../metadata_reader.dart';
import '../models.dart';
import '../relative_path.dart';
import '../storage_root.dart';

/// A requested change of the cover.
sealed class CoverChange {
  const CoverChange();

  /// Use [imageBytes] (a JPEG or PNG, up to [CoverLimits.maxInputBytes]) as
  /// the cover. It is re-encoded to a bounded JPEG.
  const factory CoverChange.set(Uint8List imageBytes) = SetCover;

  /// Remove the cover. Removing a custom cover shows the cover the import
  /// found (or the one enrichment filled) again when there is one; removing
  /// any other cover leaves the book without one, which shows the
  /// typographic fallback. Enrichment does not fill it again.
  const factory CoverChange.remove() = RemoveCover;
}

/// See [CoverChange.set].
final class SetCover extends CoverChange {
  const SetCover(this.imageBytes);

  /// The picked image file's bytes.
  final Uint8List imageBytes;
}

/// See [CoverChange.remove].
final class RemoveCover extends CoverChange {
  const RemoveCover();
}

/// The fields to change; a null field stays as it is.
final class BookEdit {
  const BookEdit({
    this.title,
    this.author,
    this.cover,
    this.narrators,
    this.series,
    this.description,
    this.publisher,
    this.releaseDate,
    this.language,
    this.isbn,
  });

  /// The new title (trimmed; must not be empty).
  final String? title;

  /// The new author; `FieldChange(null)` (or blank) clears it.
  final FieldChange<String?>? author;

  /// The new cover or its removal.
  final CoverChange? cover;

  /// The other details (complete-book-details D1). A [FieldChange] with a
  /// null, blank or empty value clears the detail and keeps it from being
  /// filled again; the limits and checks are those of [encodeDetail].
  final FieldChange<List<String>?>? narrators;
  final FieldChange<BookSeries?>? series;
  final FieldChange<String?>? description;
  final FieldChange<String?>? publisher;
  final FieldChange<String?>? releaseDate;
  final FieldChange<String?>? language;
  final FieldChange<String?>? isbn;

  /// The detail changes by field.
  Map<MissingDetail, FieldChange<Object?>?> get detailChanges => {
    MissingDetail.narrators: narrators,
    MissingDetail.series: series,
    MissingDetail.description: description,
    MissingDetail.publisher: publisher,
    MissingDetail.releaseDate: releaseDate,
    MissingDetail.language: language,
    MissingDetail.isbn: isbn,
  };
}

/// Why an edit was refused. Nothing was changed.
enum BookEditProblem {
  /// The title is empty after trimming.
  emptyTitle,

  /// The title is longer than [maxBookTitleLength].
  titleTooLong,

  /// The author is longer than [maxAuthorLength].
  authorTooLong,

  /// A value of [BookEditRejected.field] is longer, or has more entries, than
  /// [BookDetailLimits] allows.
  detailTooLong,

  /// A value of [BookEditRejected.field] is not a date, a language tag, an
  /// ISBN or a name.
  detailInvalid,

  /// The image is not a JPEG or PNG, is too large, or cannot be decoded.
  coverUnreadable,

  /// The id is unknown, or the item is a folder and author or cover was
  /// asked for.
  notFound,

  /// A sibling folder already has this name (folders only).
  nameConflict,

  /// The cover file could not be written or the library could not be
  /// updated.
  failed,
}

/// The outcome of [BookEditor.edit].
sealed class BookEditResult {
  const BookEditResult();
}

/// The edit was applied; [item] is the book (or folder) as it is now.
final class BookEdited extends BookEditResult {
  const BookEdited(this.item);

  /// The edited book or folder.
  final LibraryItem item;
}

/// The edit was refused and nothing changed.
final class BookEditRejected extends BookEditResult {
  const BookEditRejected(this.problem, this.message, {this.field});

  /// Machine-readable reason.
  final BookEditProblem problem;

  /// Human-readable detail.
  final String message;

  /// The detail the problem is about, for [BookEditProblem.detailTooLong] and
  /// [BookEditProblem.detailInvalid].
  final MissingDetail? field;
}

/// Edits a book's details. Never touches the audio files.
///
/// A new cover is stored as `Covers/<id>.custom-<time>.jpg`, next to the
/// cover the import found (`Covers/<id>.jpg`), which is kept so removing the
/// custom cover brings it back. A linked book is edited the same way.
///
/// Author and cover edits are remembered as the user's own (see
/// [LibraryRepository.editedByUser]): enrichment (`fillMissingDetails`)
/// never fills a field the user edited or removed, so a removed cover stays
/// removed and an author the user cleared stays blank.
final class BookEditor {
  BookEditor({
    required LibraryRepository repository,
    required this._resolver,
    required ImportFileSystem fileSystem,
    DateTime Function()? clock,
    Future<CoverImage?> Function(Uint8List bytes)? encodeCover,
  }) : _repo = repository,
       _fs = fileSystem,
       _clock = clock ?? DateTime.now,
       _encode = encodeCover ?? ((bytes) async => reencodeCover(bytes));

  final LibraryRepository _repo;
  final StorageResolver _resolver;
  final ImportFileSystem _fs;
  final DateTime Function() _clock;
  final Future<CoverImage?> Function(Uint8List bytes) _encode;

  static const _customInfix = '.custom-';

  /// Whether [coverPath] is a cover the user set with this editor.
  static bool isCustomCover(String? coverPath) =>
      coverPath != null &&
      coverPath.startsWith('${ImportLayout.coversDirectory}/') &&
      coverPath.contains(_customInfix);

  /// Applies [edit] to the book or folder [id]. Validation comes first, so a
  /// refused edit changes nothing; the cover file is written before the
  /// library row and removed again when the row cannot be updated.
  Future<BookEditResult> edit(String id, BookEdit edit) async {
    final LibraryItem? item;
    try {
      item = await _repo.getItem(id);
    } on Object catch (e) {
      return BookEditRejected(BookEditProblem.failed, '$e');
    }
    if (item == null) {
      return BookEditRejected(BookEditProblem.notFound, 'No item $id.');
    }
    final title = edit.title?.trim();
    if (title != null) {
      if (title.isEmpty) {
        return const BookEditRejected(
          BookEditProblem.emptyTitle,
          'A title cannot be empty.',
        );
      }
      if (title.runes.length > maxBookTitleLength) {
        return const BookEditRejected(
          BookEditProblem.titleTooLong,
          'A title can have at most $maxBookTitleLength characters.',
        );
      }
    }
    final author = edit.author?.value?.trim();
    if (author != null && author.runes.length > maxAuthorLength) {
      return const BookEditRejected(
        BookEditProblem.authorTooLong,
        'An author can have at most $maxAuthorLength characters.',
      );
    }
    for (final MapEntry(key: field, value: change)
        in edit.detailChanges.entries) {
      if (change == null) continue;
      final problem = encodeDetail(field, change.value, lenient: false).problem;
      if (problem != null) return _detailRejected(field, problem);
    }
    if (item is! LibraryBook) {
      if (edit.author != null ||
          edit.cover != null ||
          edit.detailChanges.values.any((c) => c != null)) {
        return const BookEditRejected(
          BookEditProblem.notFound,
          'A folder has only a title.',
        );
      }
      try {
        if (title != null) await _repo.rename(id, title);
        return BookEdited((await _repo.getItem(id)) ?? item);
      } on LibraryException catch (e) {
        return BookEditRejected(_problemOf(e), e.message);
      }
    }

    final previousCover = item.coverPath;
    RelativePath? written;
    FieldChange<String?>? coverChange;
    try {
      switch (edit.cover) {
        case null:
          break;
        case SetCover(:final imageBytes):
          final image = await _encode(imageBytes);
          if (image == null) {
            return const BookEditRejected(
              BookEditProblem.coverUnreadable,
              'The image could not be read as a JPEG or PNG.',
            );
          }
          written = await _writeCover(id, image);
          coverChange = FieldChange(written.value);
        case RemoveCover():
          // A custom cover gives way to the cover the import found, when
          // its file is still there; any other cover is hidden.
          String? fallback;
          if (isCustomCover(previousCover)) {
            final standard = ImportLayout.coverPath(id);
            final kept = await _fs.stat(_resolver.resolve(standard));
            if (kept != null) fallback = standard.value;
          }
          coverChange = FieldChange(fallback);
      }
    } on ImportIoException catch (e) {
      return BookEditRejected(BookEditProblem.failed, e.message);
    }

    final BookEditResult result;
    try {
      final updated = await _repo.updateBookDetails(
        id,
        title: title,
        author: edit.author == null ? null : FieldChange(author),
        coverPath: coverChange,
        narrators: edit.narrators,
        series: edit.series,
        description: edit.description,
        publisher: edit.publisher,
        releaseDate: edit.releaseDate,
        language: edit.language,
        isbn: edit.isbn,
      );
      result = BookEdited(updated);
    } on LibraryException catch (e) {
      if (written != null) await _deleteQuietly(written.value);
      return BookEditRejected(_problemOf(e), e.message);
    } on Object catch (e) {
      if (written != null) await _deleteQuietly(written.value);
      return BookEditRejected(BookEditProblem.failed, '$e');
    }
    // The cover this edit replaced, when it was a custom one, is garbage now.
    if (coverChange != null &&
        isCustomCover(previousCover) &&
        previousCover != written?.value) {
      await _deleteQuietly(previousCover!);
    }
    return result;
  }

  BookEditRejected _detailRejected(
    MissingDetail field,
    DetailProblem why,
  ) => BookEditRejected(
    why == DetailProblem.tooLong
        ? BookEditProblem.detailTooLong
        : BookEditProblem.detailInvalid,
    'The ${field.name} is ${why == DetailProblem.tooLong ? 'too long' : 'not valid'}.',
    field: field,
  );

  BookEditProblem _problemOf(LibraryException e) => switch (e.kind) {
    LibraryErrorKind.invalidTitle => BookEditProblem.emptyTitle,
    LibraryErrorKind.nameTooLong => BookEditProblem.titleTooLong,
    LibraryErrorKind.notFound => BookEditProblem.notFound,
    LibraryErrorKind.nameConflict => BookEditProblem.nameConflict,
    _ => BookEditProblem.failed,
  };

  Future<RelativePath> _writeCover(String id, CoverImage image) async {
    final rel = RelativePath.parse(
      '${ImportLayout.coversDirectory}/$id$_customInfix'
      '${_clock().microsecondsSinceEpoch}.jpg',
    );
    final dirRel = RelativePath.parse(ImportLayout.coversDirectory);
    final dir = _resolver.resolve(dirRel);
    final temp = _resolver.resolve(
      RelativePath.parse(
        '${ImportLayout.coversDirectory}/${ImportLayout.tempPrefix}$id-edit'
        '${ImportLayout.tempSuffix}',
      ),
    );
    await _fs.createDirectory(dir, recursive: true);
    final root = await _fs.resolveLinks(_resolver.root.path);
    final real = await _fs.resolveLinks(dir);
    if (!real.startsWith('$root/') && !real.startsWith('$root\\')) {
      throw const ImportIoException(
        ImportIoErrorKind.permissionDenied,
        'Covers/ leads outside the storage root.',
      );
    }
    try {
      if (await _fs.stat(temp) != null) await _fs.delete(temp);
      final writer = await _fs.createWrite(temp);
      try {
        await writer.write(image.bytes, image.bytes.length);
        await writer.flush();
      } finally {
        await writer.close();
      }
      await _fs.rename(temp, _resolver.resolve(rel));
    } on ImportIoException {
      await _fs.delete(temp).catchError((Object _) {});
      rethrow;
    }
    return rel;
  }

  Future<void> _deleteQuietly(String relative) async {
    try {
      await _fs.delete(_resolver.resolve(RelativePath.parse(relative)));
    } on Object {
      // A leftover file in Covers/ is removed with the book.
    }
  }
}
