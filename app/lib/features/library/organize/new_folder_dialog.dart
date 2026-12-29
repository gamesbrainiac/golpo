import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/library/organize/organize_actions.dart';
import 'package:golpo/features/library/organize/organize_text.dart';
import 'package:golpo/features/library/widgets/scrolling_dialog.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:material_ui/material_ui.dart';

/// Keys of the dialog that asks for the name of a new folder.
const newFolderDialogKey = ValueKey('new-folder-dialog');
const newFolderNameKey = ValueKey('new-folder-name');
const newFolderCancelKey = ValueKey('new-folder-cancel');
const newFolderCreateKey = ValueKey('new-folder-create');

/// Asks for a name and moves [items] into a new folder of that name on the
/// level [parentId], in one transaction. Answers whether they moved. A name
/// that cannot be used is said in the dialog, which stays open.
Future<bool> moveIntoNamedFolder(
  BuildContext context,
  WidgetRef ref,
  List<LibraryItem> items, {
  required String? parentId,
}) async {
  if (items.isEmpty) return false;
  final messages = ShelfMessages.of(context);
  final repo = await ref.read(libraryRepositoryProvider.future);
  if (!context.mounted) return false;
  final made = await showDialog<({LibraryFolder folder, LibraryMoveUndo undo})>(
    context: context,
    builder: (_) => _NewFolderDialog(
      create: (name) => repo.moveIntoNewFolder(
        [for (final item in items) item.id],
        title: name,
        parentId: parentId,
      ),
      failure: (error) => organizeFailureMessage(error, items.first),
    ),
  );
  if (made == null) return false;
  messages.moved(
    repo,
    movedToNewFolderText(items.length, items.first.title, made.folder.title),
    made.undo,
  );
  return true;
}

class _NewFolderDialog extends StatefulWidget {
  const _NewFolderDialog({required this.create, required this.failure});

  final Future<({LibraryFolder folder, LibraryMoveUndo undo})> Function(
    String name,
  )
  create;

  /// What to say about an error that is not about the name.
  final String Function(Object error) failure;

  @override
  State<_NewFolderDialog> createState() => _NewFolderDialogState();
}

class _NewFolderDialogState extends State<_NewFolderDialog> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final made = await widget.create(_name.text);
      if (mounted) Navigator.of(context).pop(made);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          LibraryException(kind: LibraryErrorKind.invalidTitle) =>
            newFolderEmptyText,
          LibraryException(kind: LibraryErrorKind.nameTooLong) =>
            newFolderTooLongText,
          LibraryException(kind: LibraryErrorKind.nameConflict) =>
            newFolderTakenText,
          _ => widget.failure(error),
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScrollingDialog(
      key: newFolderDialogKey,
      title: Semantics(header: true, child: const Text(newFolderText)),
      content: TextField(
        key: newFolderNameKey,
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => unawaited(_create()),
        decoration: InputDecoration(
          labelText: newFolderFieldLabel,
          errorText: _error,
          errorMaxLines: 3,
        ),
      ),
      actions: [
        TextButton(
          key: newFolderCancelKey,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(moveCancelText),
        ),
        FilledButton(
          key: newFolderCreateKey,
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: _busy ? null : () => unawaited(_create()),
          child: const Text(newFolderCreateText),
        ),
      ],
    );
  }
}
