import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
  }

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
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
    final edit = BookEdit(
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
        Navigator.of(context).pop();
      case BookEditRejected(:final problem):
        setState(() {
          _saving = false;
          switch (problem) {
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
            onPressed: _saving ? null : () => unawaited(_save()),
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
              ],
            ),
          ),
        ),
      ),
    );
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
