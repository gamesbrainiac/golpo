/// The two questions the Companion text card asks before it changes a link
/// (add-companion-texts task 1.28): replace the linked text with a picked
/// file, and use a file that is not the one that was backed up.
///
/// These are plain dialogs on the root navigator so the card's port can ask
/// without a [BuildContext]. Task 1.21 owns the final wording and layout of
/// the replace confirmation; the port only needs a yes or a no.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:golpo/features/companion_text/card_state.dart';
import 'package:golpo/platform/text_picker/text_file_picker.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/golpo_core.dart' show CompanionTextLink;
import 'package:material_ui/material_ui.dart';

const companionReplaceDialogKey = ValueKey('companion-replace-dialog');
const companionReplaceConfirmKey = ValueKey('companion-replace-confirm');
const companionDifferentFileDialogKey = ValueKey(
  'companion-different-file-dialog',
);
const companionDifferentFileConfirmKey = ValueKey(
  'companion-different-file-confirm',
);

/// What the card's port asks the user.
abstract interface class CompanionTextConfirmations {
  /// Replace [current] with [next]? The old text stays on the device as an
  /// unlinked text.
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

/// Asks with an [AlertDialog] on the root navigator; no navigator (nothing
/// on screen) answers no.
final class DialogCompanionTextConfirmations
    implements CompanionTextConfirmations {
  const DialogCompanionTextConfirmations(this._navigator);

  final GlobalKey<NavigatorState> _navigator;

  @override
  Future<bool> replace(CompanionTextLink current, PickedTextFile next) => _ask(
    key: companionReplaceDialogKey,
    confirmKey: companionReplaceConfirmKey,
    title: 'Replace the text?',
    body:
        'Replace "${CompanionCardText.clip(current.title)}" with '
        '"${CompanionCardText.clip(next.name)}"? The current text stays on '
        'this device as an unlinked text.',
    confirm: 'Replace',
  );

  @override
  Future<bool> differentFile(CompanionTextLink current) => _ask(
    key: companionDifferentFileDialogKey,
    confirmKey: companionDifferentFileConfirmKey,
    title: 'Use a different file?',
    body:
        'This file is not the one that was linked as '
        '"${CompanionCardText.clip(current.title)}". Its chapter matches '
        'and reading position may no longer fit.',
    confirm: 'Use this file',
  );

  Future<bool> _ask({
    required Key key,
    required Key confirmKey,
    required String title,
    required String body,
    required String confirm,
  }) async {
    final context = _navigator.currentContext;
    if (context == null) return false;
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(48, 48)),
    );
    final answer = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: key,
        scrollable: true,
        title: Semantics(header: true, child: Text(title)),
        content: Text(body),
        actions: [
          TextButton(
            autofocus: true,
            style: style,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(CompanionCardText.cancel),
          ),
          FilledButton(
            key: confirmKey,
            style: style,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirm),
          ),
        ],
      ),
    );
    return answer ?? false;
  }
}
