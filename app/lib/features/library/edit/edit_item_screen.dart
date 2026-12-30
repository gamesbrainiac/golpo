import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/book_detail/book_details_text.dart';
import 'package:golpo/features/book_detail/library_book_providers.dart';
import 'package:golpo/features/library/edit/book_editor_provider.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/widgets/book_cover.dart';
import 'package:golpo/widgets/covered_scroll.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the edit screen.
const editScreenKey = ValueKey('edit-screen');

/// Key of the title field.
const editTitleKey = ValueKey('edit-title');

/// Key of the author field.
const editAuthorKey = ValueKey('edit-author');

/// Key of the Save action.
const editSaveKey = ValueKey('edit-save');

/// Key of the "Choose image" action.
const editCoverChooseKey = ValueKey('edit-cover-choose');

/// Key of the "Remove cover" action.
const editCoverRemoveKey = ValueKey('edit-cover-remove');

/// Key of the message under the cover when the image or the save failed.
const editMessageKey = ValueKey('edit-message');

/// Key of the field of the detail [field] (narrators, publisher, ...).
ValueKey<String> editDetailKey(MissingDetail field) =>
    ValueKey('edit-${field.name}');

/// Key of the number field of the series.
const editSeriesNumberKey = ValueKey('edit-series-number');

const _detailFields = [
  MissingDetail.narrators,
  MissingDetail.series,
  MissingDetail.description,
  MissingDetail.publisher,
  MissingDetail.releaseDate,
  MissingDetail.language,
  MissingDetail.isbn,
];

/// Opens the edit screen for [item] (a book: title, author and cover; a
/// folder: its name). Resolves when the screen closes.
Future<void> showEditItemScreen(BuildContext context, LibraryItem item) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => EditItemScreen(item: item)),
  );
}

/// Edits the details of a book or folder through `BookEditor.edit`.
///
/// The form scrolls, so it works in landscape and at 200% text scale. An
/// empty title is refused by the editor and shown as an error on the field;
/// the screen stays open with what the user typed.
class EditItemScreen extends ConsumerStatefulWidget {
  const EditItemScreen({super.key, required this.item});

  final LibraryItem item;

  @override
  ConsumerState<EditItemScreen> createState() => _EditItemScreenState();
}

class _EditItemScreenState extends ConsumerState<EditItemScreen> {
  late final TextEditingController _title;
  late final TextEditingController _author;
  final _details = {for (final f in _detailFields) f: TextEditingController()};
  final _seriesNumber = TextEditingController();

  /// What the detail fields held when loaded; only a changed one is saved.
  final _initial = <MissingDetail, String>{};
  String _initialNumber = '';
  bool _detailsLoaded = false;
  final _detailErrors = <MissingDetail, String>{};
  CoverChange? _cover;
  Uint8List? _pickedPreview;
  String? _titleError;
  String? _authorError;
  String? _message;
  bool _saving = false;

  LibraryBook? get _book {
    final item = widget.item;
    return item is LibraryBook ? item : null;
  }

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.item.title);
    _author = TextEditingController(text: _book?.author ?? '');
    if (_book != null) unawaited(_loadDetails());
  }

  Future<void> _loadDetails() async {
    BookMetadata? meta;
    try {
      final repo = await ref.read(libraryRepositoryProvider.future);
      meta = await repo.getMetadata(widget.item.id);
    } on Object {
      meta = null;
    }
    if (!mounted) return;
    setState(() {
      if (meta != null) {
        _details[MissingDetail.narrators]!.text =
            meta.narrators.value?.join('\n') ?? '';
        _details[MissingDetail.series]!.text = meta.series.value?.name ?? '';
        _seriesNumber.text = meta.series.value?.number ?? '';
        _details[MissingDetail.description]!.text =
            meta.description.value ?? '';
        _details[MissingDetail.publisher]!.text = meta.publisher.value ?? '';
        _details[MissingDetail.releaseDate]!.text =
            meta.releaseDate.value ?? '';
        _details[MissingDetail.language]!.text = meta.language.value ?? '';
        _details[MissingDetail.isbn]!.text = meta.isbn.value ?? '';
      }
      for (final f in _detailFields) {
        _initial[f] = _details[f]!.text;
      }
      _initialNumber = _seriesNumber.text;
      _detailsLoaded = true;
    });
  }

  /// The change the user made to [field]; null when it is as it was.
  FieldChange<Object?>? _changeOf(MissingDetail field) {
    final text = _details[field]!.text;
    final number = _seriesNumber.text;
    final same =
        text.trim() == (_initial[field] ?? '').trim() &&
        (field != MissingDetail.series ||
            number.trim() == _initialNumber.trim());
    if (same) return null;
    final value = text.trim();
    return switch (field) {
      MissingDetail.narrators => FieldChange<List<String>?>([
        for (final line in text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ]),
      MissingDetail.series => FieldChange<BookSeries?>(
        value.isEmpty
            ? null
            : BookSeries(value, number.trim().isEmpty ? null : number.trim()),
      ),
      _ => FieldChange<String?>(value.isEmpty ? null : value),
    };
  }

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    for (final c in _details.values) {
      c.dispose();
    }
    _seriesNumber.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    setState(() => _message = null);
    try {
      final bytes = await ref.read(coverImagePickerProvider).pickImage();
      if (bytes == null || !mounted) return;
      setState(() {
        _cover = CoverChange.set(bytes);
        _pickedPreview = bytes;
      });
    } on Object {
      if (mounted) setState(() => _message = 'Could not open the picker.');
    }
  }

  void _remove() {
    setState(() {
      _cover = const CoverChange.remove();
      _pickedPreview = null;
      _message = null;
    });
  }

  Future<void> _save() async {
    final book = _book;
    final title = _title.text;
    final author = _author.text;
    final seriesChange = book == null ? null : _changeOf(MissingDetail.series);
    if (seriesChange != null &&
        seriesChange.value == null &&
        _seriesNumber.text.trim().isNotEmpty) {
      setState(() {
        _detailErrors
          ..clear()
          ..[MissingDetail.series] = BookDetailsText.seriesNeedsName;
      });
      return;
    }
    FieldChange<T?>? change<T>(MissingDetail f) =>
        book == null ? null : _changeOf(f) as FieldChange<T?>?;
    final edit = BookEdit(
      narrators: change<List<String>>(MissingDetail.narrators),
      series: change<BookSeries>(MissingDetail.series),
      description: change<String>(MissingDetail.description),
      publisher: change<String>(MissingDetail.publisher),
      releaseDate: change<String>(MissingDetail.releaseDate),
      language: change<String>(MissingDetail.language),
      isbn: change<String>(MissingDetail.isbn),
      title: title == widget.item.title ? null : title,
      author: book == null || author.trim() == (book.author ?? '').trim()
          ? null
          : FieldChange(author),
      cover: _cover,
    );
    setState(() {
      _saving = true;
      _titleError = null;
      _authorError = null;
      _message = null;
      _detailErrors.clear();
    });
    final BookEditResult result;
    try {
      final editor = await ref.read(bookEditorProvider.future);
      result = await editor.edit(widget.item.id, edit);
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Could not save. Nothing was changed.';
      });
      return;
    }
    if (!mounted) return;
    switch (result) {
      case BookEdited():
        // The details are stored apart from the book: read them again.
        ref.invalidate(libraryBookMetadataProvider(widget.item.id));
        Navigator.of(context).pop();
      case BookEditRejected(:final problem, :final field):
        setState(() {
          _saving = false;
          switch (problem) {
            case BookEditProblem.detailTooLong || BookEditProblem.detailInvalid:
              if (field == null) {
                _message = 'Could not save. Nothing was changed.';
              } else {
                _detailErrors[field] = BookDetailsText.refused(field, problem);
              }
            case BookEditProblem.emptyTitle:
              _titleError = 'Enter a title.';
            case BookEditProblem.titleTooLong:
              _titleError =
                  'Use at most $maxBookTitleLength characters for the title.';
            case BookEditProblem.nameConflict:
              _titleError = 'A folder with this name already exists here.';
            case BookEditProblem.authorTooLong:
              _authorError =
                  'Use at most $maxAuthorLength characters for the author.';
            case BookEditProblem.coverUnreadable:
              _message =
                  'That image could not be used. Choose a JPEG or PNG '
                  'that is not too large.';
            case BookEditProblem.notFound:
              _message = 'This item is no longer in the library.';
            case BookEditProblem.failed:
              _message = 'Could not save. Nothing was changed.';
          }
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final theme = Theme.of(context);
    final hasCover =
        _cover is SetCover ||
        (_cover is! RemoveCover && book?.coverPath != null);
    final currentBytes = book?.coverPath == null || _cover != null
        ? null
        : ref.watch(coverBytesProvider(book!.coverPath!)).value;
    final customCover = BookEditor.isCustomCover(book?.coverPath);
    return Scaffold(
      key: editScreenKey,
      appBar: AppBar(
        title: Text(book == null ? 'Rename folder' : 'Edit details'),
        actions: [
          TextButton(
            key: editSaveKey,
            onPressed: _saving || (book != null && !_detailsLoaded)
                ? null
                : () => unawaited(_save()),
            child: const Text('Save'),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: CoveredListView(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                16 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                TextField(
                  key: editTitleKey,
                  controller: _title,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Title',
                    errorText: _titleError,
                  ),
                ),
                if (book != null) ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: editAuthorKey,
                    controller: _author,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: 'Author',
                      errorText: _authorError,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Cover', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _preview(book.title, currentBytes),
                      OutlinedButton(
                        key: editCoverChooseKey,
                        onPressed: _saving ? null : () => unawaited(_choose()),
                        child: const Text('Choose image'),
                      ),
                      OutlinedButton(
                        key: editCoverRemoveKey,
                        onPressed: _saving || !hasCover ? null : _remove,
                        child: Text(
                          customCover || _cover is SetCover
                              ? 'Remove custom cover'
                              : 'Remove cover',
                        ),
                      ),
                    ],
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _message!,
                      key: editMessageKey,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
                if (book != null) ..._detailFieldsWidgets(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _detailFieldsWidgets() {
    Widget field(
      MissingDetail f, {
      String? hint,
      int? maxLines = 1,
      TextInputType? type,
      TextCapitalization caps = TextCapitalization.none,
    }) => Padding(
      padding: const EdgeInsets.only(top: 16),
      child: TextField(
        key: editDetailKey(f),
        controller: _details[f],
        enabled: _detailsLoaded,
        minLines: maxLines == 1 ? 1 : 3,
        maxLines: maxLines,
        keyboardType: maxLines == 1 ? type : TextInputType.multiline,
        textCapitalization: caps,
        decoration: InputDecoration(
          labelText: BookDetailsText.label(f),
          helperText: hint,
          helperMaxLines: 3,
          errorText: _detailErrors[f],
          errorMaxLines: 4,
        ),
      ),
    );
    return [
      const SizedBox(height: 24),
      Text(
        BookDetailsText.heading,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      const SizedBox(height: 4),
      Text(
        BookDetailsText.clearedHint,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      field(
        MissingDetail.narrators,
        hint: BookDetailsText.narratorsHint,
        maxLines: null,
        caps: TextCapitalization.words,
      ),
      field(MissingDetail.series, caps: TextCapitalization.words),
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: TextField(
          key: editSeriesNumberKey,
          controller: _seriesNumber,
          enabled: _detailsLoaded,
          decoration: const InputDecoration(
            labelText: BookDetailsText.seriesNumber,
          ),
        ),
      ),
      field(MissingDetail.description, maxLines: null),
      field(MissingDetail.publisher, caps: TextCapitalization.words),
      field(
        MissingDetail.releaseDate,
        hint: BookDetailsText.releaseDateHint,
        type: TextInputType.datetime,
      ),
      field(MissingDetail.language, hint: BookDetailsText.languageHint),
      field(MissingDetail.isbn, type: TextInputType.visiblePassword),
    ];
  }

  Widget _preview(String title, Uint8List? currentBytes) {
    final picked = _pickedPreview;
    if (picked != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(
          picked,
          width: 96,
          height: 96,
          cacheWidth: 192,
          fit: BoxFit.cover,
          semanticLabel: 'Chosen cover',
          errorBuilder: (_, _, _) => BookCover(title: title, size: 96),
        ),
      );
    }
    return BookCover(
      title: title,
      size: 96,
      imageBytes: _cover is RemoveCover ? null : currentBytes,
    );
  }
}
