import 'package:golpo/features/player/bookmark_text.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Key of the note field in the edit dialog, for tests.
const bookmarkNoteFieldKey = ValueKey('bookmark-note-field');

/// Key of the Save button of the edit dialog.
const bookmarkNoteSaveKey = ValueKey('bookmark-note-save');

/// Key of the Cancel button of the edit dialog.
const bookmarkNoteCancelKey = ValueKey('bookmark-note-cancel');

/// Asks for a new note for [bookmark]. Resolves to the text the user saved
/// (empty clears the note) or null when they cancelled.
Future<String?> showBookmarkNoteDialog(
  BuildContext context,
  Bookmark bookmark,
) {
  return showDialog<String>(
    context: context,
    builder: (_) => _NoteDialog(bookmark: bookmark),
  );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog({required this.bookmark});

  final Bookmark bookmark;

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.bookmark.note ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const target = Size(44, 44);
    return AlertDialog(
      title: const Text(bookmarkEditTitle),
      scrollable: true,
      content: TextField(
        key: bookmarkNoteFieldKey,
        controller: _controller,
        autofocus: true,
        maxLength: BookmarkService.maxNoteLength,
        minLines: 1,
        maxLines: 5,
        textInputAction: TextInputAction.newline,
        decoration: InputDecoration(
          labelText: bookmarkNoteLabel,
          helperText: widget.bookmark.isManual ? null : bookmarkNoteAutoHint,
          helperMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          key: bookmarkNoteCancelKey,
          style: TextButton.styleFrom(minimumSize: target),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(bookmarkNoteCancel),
        ),
        FilledButton(
          key: bookmarkNoteSaveKey,
          style: FilledButton.styleFrom(minimumSize: target),
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text(bookmarkNoteSave),
        ),
      ],
    );
  }
}
