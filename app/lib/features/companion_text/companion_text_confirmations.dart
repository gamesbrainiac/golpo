/// The questions the Companion text card asks before it changes a link
/// (add-companion-texts tasks 1.21 and 1.28): replace the linked text with a
/// picked file, unlink (Keep file, Delete file, Cancel) and use a file that
/// is not the one that was backed up.
///
/// The replace and "different file" questions are dialogs on the root
/// navigator so the card's port can ask without a [BuildContext]; the unlink
/// dialog is shown from the card's own context so that focus returns to the
/// Unlink action. Titles of texts are untrusted plain text: they are cut in
/// the middle when long (both ends stay readable) and never interpreted.
///
/// Every dialog: Cancel is focused first, the title is a header, every action
/// is at least 48 pt tall and has its full label, the actions stack
/// vertically when they do not fit (200 percent text on 320 pt), the choice
/// is taken once however often it is tapped, and dismissing the dialog is
/// Cancel.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart'
    show CompanionTextLink, UnlinkChoice, formatStorageSize;
import 'package:material_ui/material_ui.dart';

const companionReplaceDialogKey = ValueKey('companion-replace-dialog');
const companionReplaceCancelKey = ValueKey('companion-replace-cancel');
const companionReplaceConfirmKey = ValueKey('companion-replace-confirm');
const companionDifferentFileDialogKey = ValueKey(
  'companion-different-file-dialog',
);
const companionDifferentFileCancelKey = ValueKey(
  'companion-different-file-cancel',
);
const companionDifferentFileConfirmKey = ValueKey(
  'companion-different-file-confirm',
);
const companionUnlinkDialogKey = ValueKey('companion-unlink-dialog');
const companionUnlinkCancelKey = ValueKey('companion-unlink-cancel');
const companionUnlinkKeepKey = ValueKey('companion-unlink-keep');
const companionUnlinkDeleteKey = ValueKey('companion-unlink-delete');

/// The words of the dialogs.
abstract final class CompanionDialogText {
  static const replaceTitle = 'Replace the text?';
  static const replaceConfirm = 'Replace';
  static const replaceKept =
      'The current text\'s file stays on this device under Settings > '
      'Storage > Unlinked texts.';
  static const replaceLost =
      'Its reading position, chapter matches and corrections for this '
      'audiobook are discarded and cannot be brought back.';

  static const differentTitle = 'Use a different file?';
  static const differentConfirm = 'Use this file';

  static const unlinkKeepLine =
      'Keep file: the text stays on this device under Settings > Storage > '
      'Unlinked texts, and its place is remembered if you link it again.';
  static const unlinkDeleteLine =
      'Delete file: the file and everything remembered for it are removed. '
      'This cannot be undone.';
  static const unlinkUnchanged = 'The audiobook is not changed.';

  /// The most characters of a title shown in a dialog.
  static const maxTitleShown = 48;

  /// [text] cut in the middle to [max] characters when longer, so both the
  /// start and the end stay readable ("The Adventures … Holmes").
  static String middleClip(String text, {int max = maxTitleShown}) {
    final t = text.trim();
    final runes = t.runes.toList();
    if (runes.length <= max) return t;
    final keep = max - 1;
    final head = (keep + 1) ~/ 2;
    final tail = keep - head;
    return '${String.fromCharCodes(runes.take(head))}…'
        '${String.fromCharCodes(runes.skip(runes.length - tail))}';
  }

  /// `"Dracula" (EPUB, 1.1 MB)`; the parts that are unknown are left out.
  static String describe(String title, {String? format, int? sizeBytes}) {
    final parts = [
      ?format,
      if (sizeBytes != null) formatStorageSize(sizeBytes),
    ];
    final name = '"${middleClip(title)}"';
    return parts.isEmpty ? name : '$name (${parts.join(', ')})';
  }

  /// "EPUB" for `Dracula.epub`; null for an extension that is not a text
  /// format (the format is decided by content, the name is only a hint).
  static String? formatHint(String fileName) {
    final dot = fileName.lastIndexOf('.');
    if (dot < 0) return null;
    final ext = fileName.substring(dot + 1).toLowerCase();
    return const {'epub', 'mobi', 'txt'}.contains(ext)
        ? ext.toUpperCase()
        : null;
  }
}

/// What the card's port asks the user.
abstract interface class CompanionTextConfirmations {
  /// Replace [current] with [next]? The old text stays on the device as an
  /// unlinked text; what was remembered for it in this book is discarded.
  Future<bool> replace(CompanionTextLink current, PickedTextFile next);

  /// The picked file is not the one that was linked to [current] when the
  /// backup was made: use it anyway?
  Future<bool> differentFile(CompanionTextLink current);
}

/// The confirmations of this scope; tests override it.
final companionTextConfirmationsProvider = Provider<CompanionTextConfirmations>(
  (ref) =>
      DialogCompanionTextConfirmations(ref.watch(rootNavigatorKeyProvider)),
);

/// Asks with dialogs on the root navigator; no navigator (nothing on screen)
/// answers no.
final class DialogCompanionTextConfirmations
    implements CompanionTextConfirmations {
  const DialogCompanionTextConfirmations(this._navigator);

  final GlobalKey<NavigatorState> _navigator;

  @override
  Future<bool> replace(CompanionTextLink current, PickedTextFile next) async {
    final context = _navigator.currentContext;
    if (context == null) return false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (_) => _ChoiceDialog<bool>(
        dialogKey: companionReplaceDialogKey,
        title: CompanionDialogText.replaceTitle,
        paragraphs: [
          'Now linked: ${CompanionDialogText.describe(current.title, format: current.format.wireName.toUpperCase(), sizeBytes: current.size)}',
          'New: ${CompanionDialogText.describe(next.name, format: CompanionDialogText.formatHint(next.name), sizeBytes: next.sizeBytes)}',
          CompanionDialogText.replaceKept,
          CompanionDialogText.replaceLost,
        ],
        cancelKey: companionReplaceCancelKey,
        choices: const [
          _Choice(
            key: companionReplaceConfirmKey,
            label: CompanionDialogText.replaceConfirm,
            value: true,
            destructive: true,
          ),
        ],
      ),
    );
    return answer ?? false;
  }

  @override
  Future<bool> differentFile(CompanionTextLink current) async {
    final context = _navigator.currentContext;
    if (context == null) return false;
    final answer = await showDialog<bool>(
      context: context,
      builder: (_) => _ChoiceDialog<bool>(
        dialogKey: companionDifferentFileDialogKey,
        title: CompanionDialogText.differentTitle,
        paragraphs: [
          'This file is not the one that was linked as '
              '"${CompanionDialogText.middleClip(current.title)}" before.',
          'Its chapter matches and reading position were made for the '
              'earlier file and may not fit this one.',
        ],
        cancelKey: companionDifferentFileCancelKey,
        choices: const [
          _Choice(
            key: companionDifferentFileConfirmKey,
            label: CompanionDialogText.differentConfirm,
            value: true,
          ),
        ],
      ),
    );
    return answer ?? false;
  }
}

/// Asks Keep file, Delete file or Cancel for the text [title] (of [format]
/// and [sizeLabel] when known). Null is Cancel (also a dismissed dialog).
/// Shown from [context], so focus returns to the action that opened it.
Future<UnlinkChoice?> showUnlinkDialog(
  BuildContext context, {
  required String title,
  String? format,
  String? sizeLabel,
}) {
  final parts = [?format, ?sizeLabel];
  final name = parts.isEmpty ? '' : ' (${parts.join(', ')})';
  return showDialog<UnlinkChoice>(
    context: context,
    builder: (_) => _ChoiceDialog<UnlinkChoice>(
      dialogKey: companionUnlinkDialogKey,
      title: 'Unlink "${CompanionDialogText.middleClip(title)}"?',
      paragraphs: [
        if (name.isNotEmpty) 'This text$name is linked to this audiobook.',
        CompanionDialogText.unlinkKeepLine,
        CompanionDialogText.unlinkDeleteLine,
        CompanionDialogText.unlinkUnchanged,
      ],
      cancelKey: companionUnlinkCancelKey,
      choices: const [
        _Choice(
          key: companionUnlinkKeepKey,
          label: CompanionCardText.keepFile,
          value: UnlinkChoice.keepFile,
        ),
        _Choice(
          key: companionUnlinkDeleteKey,
          label: CompanionCardText.deleteFile,
          value: UnlinkChoice.deleteFile,
          destructive: true,
        ),
      ],
    ),
  );
}

const companionClearDialogKey = ValueKey('companion-clear-corrections-dialog');
const companionClearCancelKey = ValueKey('companion-clear-corrections-cancel');
const companionClearConfirmKey = ValueKey(
  'companion-clear-corrections-confirm',
);

/// The words of the "Clear corrections" confirmation.
abstract final class ClearCorrectionsText {
  static const title = 'Clear corrections?';
  static const confirm = 'Clear corrections';
  static const fallBack =
      'The estimate goes back to a plain proportion of the chapter.';
  static const unchanged =
      'The link, the text and your listening position are not changed.';

  /// "3 corrections" or "1 correction".
  static String countOf(int count) =>
      count == 1 ? '1 correction' : '$count corrections';

  /// "This removes 3 corrections for this chapter." / "... the whole book."
  static String removes(int count, {required bool wholeBook}) =>
      'This removes ${countOf(count)} for '
      '${wholeBook ? 'the whole book' : 'this chapter'}.';
}

/// Asks whether to remove [count] corrections of this chapter or, with
/// [wholeBook], of the whole book. Cancel is focused first; null or false is
/// Cancel (also a dismissed dialog). Shown from [context].
Future<bool> showClearCorrectionsDialog(
  BuildContext context, {
  required int count,
  required bool wholeBook,
}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (_) => _ChoiceDialog<bool>(
      dialogKey: companionClearDialogKey,
      title: ClearCorrectionsText.title,
      paragraphs: [
        ClearCorrectionsText.removes(count, wholeBook: wholeBook),
        ClearCorrectionsText.fallBack,
        ClearCorrectionsText.unchanged,
      ],
      cancelKey: companionClearCancelKey,
      choices: const [
        _Choice(
          key: companionClearConfirmKey,
          label: ClearCorrectionsText.confirm,
          value: true,
          destructive: true,
        ),
      ],
    ),
  );
  return answer ?? false;
}

class _Choice<T> {
  const _Choice({
    required this.key,
    required this.label,
    required this.value,
    this.destructive = false,
  });

  final Key key;
  final String label;
  final T value;
  final bool destructive;
}

const double _minTarget = 48;

/// An alert with explanation paragraphs, a focused Cancel and [choices].
class _ChoiceDialog<T> extends StatefulWidget {
  const _ChoiceDialog({
    required this.dialogKey,
    required this.title,
    required this.paragraphs,
    required this.cancelKey,
    required this.choices,
  });

  final Key dialogKey;
  final String title;
  final List<String> paragraphs;
  final Key cancelKey;
  final List<_Choice<T>> choices;

  @override
  State<_ChoiceDialog<T>> createState() => _ChoiceDialogState<T>();
}

class _ChoiceDialogState<T> extends State<_ChoiceDialog<T>> {
  /// The dialog already answered: a second tap must not pop the route
  /// beneath it.
  bool _answered = false;

  void _answer(T? value) {
    if (_answered) return;
    _answered = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    const size = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(_minTarget, _minTarget)),
    );
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: widget.dialogKey,
      scrollable: true,
      title: Semantics(header: true, child: Text(widget.title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, text) in widget.paragraphs.indexed)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
              child: Text(text),
            ),
        ],
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actions: [
        TextButton(
          key: widget.cancelKey,
          autofocus: true,
          style: size,
          onPressed: () => _answer(null),
          child: const Text(CompanionCardText.cancel),
        ),
        for (final choice in widget.choices)
          choice.destructive
              ? FilledButton(
                  key: choice.key,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(_minTarget, _minTarget),
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  ),
                  onPressed: () => _answer(choice.value),
                  child: Text(choice.label),
                )
              : TextButton(
                  key: choice.key,
                  style: size,
                  onPressed: () => _answer(choice.value),
                  child: Text(choice.label),
                ),
      ],
    );
  }
}
